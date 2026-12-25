#!/usr/bin/env python3
"""bobr-agent-exec-guest -- run a command on the QEMU guest over its ttyS1 diag serial.

The bundled qemu runner wires the guest's second serial port (ttyS1) to a host
unix socket in the working directory (server=on,wait=off), and every image runs
an autologin-root diag console on ttyS1 (diag-console.service, in the base
system-runtime-files). Each bundle defaults its socket to its own name so
several guests can run at once: host_bundle_qemu -> diag.sock,
host_bundle_qemu_weston -> diag-weston.sock, host_bundle_qemu_gnome ->
diag-gnome.sock; pass the right one with --sock. This script connects to that
socket, runs one command in the guest's root shell, and prints its output --
turning the serial console into a clean request/response the agent can drive
from its Bash without any MCP (unix-socket connect needs no privilege, and the
working dir is local ext4 on the same kernel).

Robustness: a per-socket advisory lock serializes callers, because ttyS1 is one
shared console rather than a request-per-connection transport. Output is
delimited by nonce markers emitted by the guest shell, so login banners, the
prompt, and input echo are ignored. A Ctrl-C and `stty -echo` are sent first to
recover from a stuck line and quiet the console. `--timeout` is enforced in the
guest: each command gets a separate session and a small watchdog kills that
entire process group when its deadline expires. A timed-out command therefore
cannot keep writing into the next request.

A bare --sock name resolves against the workspace root, which is where a bundle
started there creates its socket, so this works from any directory:
    python3 bobr-recipes/tools/bobr-agent-exec-guest.py 'journalctl -b | tail'
    python3 bobr-recipes/tools/bobr-agent-exec-guest.py --timeout 60 \
        'systemctl --user status weston.service'
    python3 bobr-recipes/tools/bobr-agent-exec-guest.py --sock diag-weston.sock \
        'ls /dev/dri'

Exit code mirrors the guest command's exit code (including 124 on timeout);
3 = local connection or locking problem, 4 = invalid exit status or no complete
response after the guest timeout plus a small transport grace period.
"""

from __future__ import annotations

import argparse
import base64
import fcntl
import hashlib
import os
import secrets
import socket
import sys
import tempfile
import time

# The launchers create the diag socket under a relative path, so it lands in the
# directory they were started from: the workspace root. Resolve the default and
# any relative --sock against that root, so the tool works from any working
# directory; an absolute --sock is used as-is.
#
# Derived in named steps rather than by counting dirname() calls: this script
# has moved between tools/ and tools/dev/ and back, and a counted form landed a
# directory off each time -- silently, because every candidate is a real
# directory and all that goes missing is the socket.
TOOL_DIR = os.path.dirname(os.path.realpath(__file__))          # .../tools
RECIPES_DIR = os.path.dirname(TOOL_DIR)                         # .../bobr-recipes
SOCK_DIR = os.path.dirname(RECIPES_DIR)                         # the workspace root
DEFAULT_SOCK = "diag.sock"
TRANSPORT_GRACE_SECONDS = 5.0
COMMAND_KILL_GRACE_SECONDS = 2.0


def resolve_sock(sock: str) -> str:
    return sock if os.path.isabs(sock) else os.path.join(SOCK_DIR, sock)


def lock_path(sock_path: str) -> str:
    """Return the host-local advisory-lock path for one guest console."""
    digest = hashlib.sha256(os.fsencode(sock_path)).hexdigest()
    return os.path.join(tempfile.gettempdir(), f"bobr-agent-exec-guest-{digest}.lock")


def run_locked(sock_path: str, command: str, timeout: float) -> tuple[int, str]:
    nonce = secrets.token_hex(8)
    begin = f"{nonce}BEGIN"
    end = f"{nonce}END:"

    s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
    s.settimeout(timeout + TRANSPORT_GRACE_SECONDS)
    try:
        s.connect(sock_path)
    except (FileNotFoundError, ConnectionRefusedError, OSError) as e:
        return 3, f"bobr-agent-exec-guest: cannot connect to {sock_path}: {e}"

    # Clear any half-typed line, quiet echo/prompt, then run the command wrapped
    # in nonce markers. The command is base64-encoded and decoded by a fresh bash
    # on the guest, so it is a single line over the serial regardless of
    # newlines/quotes. `timeout bash` is insufficient here: it can terminate the
    # shell while leaving its child alive. Run the command in a separate session
    # and have a watchdog terminate its complete process group instead.
    b64 = base64.b64encode(command.encode()).decode()
    watchdog = (
        'setsid bash "$1" & P=$!; '
        '(sleep "$3"; if kill -0 -- "-$P" 2>/dev/null; then '
        ': > "$2"; kill -TERM -- "-$P" 2>/dev/null || true; '
        'sleep "$4"; kill -KILL -- "-$P" 2>/dev/null || true; fi) & W=$!; '
        'wait "$P"; S=$?; kill "$W" 2>/dev/null || true; '
        'wait "$W" 2>/dev/null || true; test -e "$2" && exit 124; exit "$S"'
    )
    wrapper = (
        f"M={nonce}; stty -echo 2>/dev/null; export PS1=''; "
        f'printf "\\n%sBEGIN\\n" "$M"; '
        'C="/tmp/bobr-agent-exec-guest-$M.command"; '
        'F="$C.timeout"; umask 077; '
        f"printf '%s' '{b64}' | base64 -d > \"$C\"; "
        f"bash -c '{watchdog}' bash \"$C\" \"$F\" {timeout} "
        f"{COMMAND_KILL_GRACE_SECONDS}; S=$?; rm -f \"$C\" \"$F\"; "
        'printf "\\n%sEND:%s\\n" "$M" "$S"\n'
    )
    try:
        s.sendall(b"\x03")           # Ctrl-C: drop any partial input line
        time.sleep(0.1)
        s.sendall(wrapper.encode())
    except OSError as e:
        s.close()
        return 3, f"bobr-agent-exec-guest: send failed: {e}"

    # Keep the transport as bytes until the complete framed response has been
    # received.  recv() may split a UTF-8 character between chunks; decoding
    # each chunk independently would replace both halves and corrupt otherwise
    # valid non-ASCII guest output.
    buf = bytearray()
    begin_bytes = begin.encode()
    end_bytes = end.encode()
    deadline = (
        time.monotonic()
        + timeout
        + COMMAND_KILL_GRACE_SECONDS
        + TRANSPORT_GRACE_SECONDS
    )
    try:
        while time.monotonic() < deadline:
            s.settimeout(max(0.1, deadline - time.monotonic()))
            try:
                chunk = s.recv(65536)
            except socket.timeout:
                break
            if not chunk:
                break
            buf.extend(chunk)
            begin_pos = buf.find(begin_bytes)
            if begin_pos < 0:
                continue
            body_start = begin_pos + len(begin_bytes)
            end_pos = buf.find(end_bytes, body_start)
            if end_pos < 0:
                continue

            # recv() can split the status even between its digits.
            status_start = end_pos + len(end_bytes)
            newline = buf.find(b"\n", status_start)
            if newline < 0:
                continue
            status = buf[status_start:newline].removesuffix(b"\r")
            if not (len(status) <= 3 and status.isdigit() and int(status) <= 255):
                return 4, "bobr-agent-exec-guest: invalid guest exit status"
            body = buf[body_start:end_pos]
            return int(status), body.strip(b"\r\n").decode("utf-8", "replace")
    finally:
        s.close()

    raw_tail = bytes(buf[-2000:]).decode("utf-8", "replace")
    return 4, (
        "bobr-agent-exec-guest: no complete response after guest timeout "
        f"({timeout}s), kill grace, and transport grace; raw tail:\n{raw_tail}"
    )


def run(sock_path: str, command: str, timeout: float) -> tuple[int, str]:
    """Serialize requests to one ttyS1 console and run one bounded command."""
    try:
        with open(lock_path(sock_path), "a", encoding="utf-8") as lock_file:
            fcntl.flock(lock_file.fileno(), fcntl.LOCK_EX)
            return run_locked(sock_path, command, timeout)
    except OSError as e:
        return 3, f"bobr-agent-exec-guest: cannot lock or use {sock_path}: {e}"


def main() -> None:
    ap = argparse.ArgumentParser(description="run a command on the QEMU guest via ttyS1")
    ap.add_argument("command", help="shell command to run in the guest (root)")
    ap.add_argument(
        "--sock",
        default=DEFAULT_SOCK,
        help=f"diag socket; a relative name resolves against {SOCK_DIR} "
        f"(default {DEFAULT_SOCK})",
    )
    ap.add_argument(
        "--timeout",
        type=float,
        default=30.0,
        help="maximum command runtime in the guest, in seconds (default 30)",
    )
    args = ap.parse_args()
    if args.timeout <= 0:
        ap.error("--timeout must be positive")
    code, out = run(resolve_sock(args.sock), args.command, args.timeout)
    sys.stdout.write(out + ("\n" if out and not out.endswith("\n") else ""))
    sys.exit(code)


if __name__ == "__main__":
    main()
