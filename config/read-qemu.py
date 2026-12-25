"""Validate qemu.json and emit NUL-delimited values for run-qemu.sh."""

import json
import os
from pathlib import Path
import sys


def unique_object(pairs):
    result = dict(pairs)
    if len(result) != len(pairs):
        raise ValueError("duplicate JSON key")
    return result


def socket_path(name, home):
    value = os.environ.get(name)
    if not value:
        return ""
    # QEMU may unlink the target before binding. Never reuse an existing name.
    path = Path(value)
    if not path.is_absolute() or not path.name or value.endswith("/"):
        raise ValueError(f"{name} must be an absolute socket path")
    directory = path.parent.resolve(strict=True)
    info = directory.stat()
    if not directory.is_dir() or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise ValueError(f"{name} requires a private directory owned by the current user")
    target = directory / path.name
    if target == home or os.path.lexists(target):
        raise ValueError(f"{name} requires an unused socket path")
    if "," in str(target) or len(os.fsencode(target)) >= 108:
        raise ValueError(f"{name} must fit a Linux Unix socket path and contain no comma")
    return str(target)


def read_settings(path):
    config = path.resolve(strict=True)
    with config.open(encoding="utf-8") as stream:
        data = json.load(stream, object_pairs_hook=unique_object)
    artifacts = ("kernel", "initrd", "rootfs")
    if not isinstance(data, dict) or set(data) != {
        "version", "variant", "memory_mib", "smp", *artifacts
    }:
        raise ValueError("expected exactly the seven qemu.json v1 fields")
    if type(data["version"]) is not int or data["version"] != 1:
        raise ValueError("expected integer version 1")
    if data["variant"] not in ("plain", "weston", "gnome"):
        raise ValueError("unknown variant")
    for key in ("memory_mib", "smp"):
        if type(data[key]) is not int or data[key] <= 0:
            raise ValueError(f"{key} must be a positive integer")
    for key in artifacts:
        value = data[key]
        if not isinstance(value, str) or not value or "\0" in value or os.path.isabs(value):
            raise ValueError(f"{key} must be a nonempty relative path")

    home = path.parent.resolve() / "bobr-home.img"
    tty = socket_path("BOBR_QEMU_TTYS1", home)
    qmp = socket_path("BOBR_QEMU_QMP", home)
    if tty and tty == qmp:
        raise ValueError("ttyS1 and QMP require distinct socket paths")
    return (
        data["variant"], str(data["memory_mib"]), str(data["smp"]),
        *(os.path.join(config.parent, data[key]) for key in artifacts), tty, qmp,
    )


if __name__ == "__main__":
    try:
        values = read_settings(Path(sys.argv[1]))
        sys.stdout.buffer.write(b"".join(value.encode() + b"\0" for value in values))
    except (OSError, ValueError, RuntimeError) as error:
        sys.exit(f"{sys.argv[1]}: {error}")
