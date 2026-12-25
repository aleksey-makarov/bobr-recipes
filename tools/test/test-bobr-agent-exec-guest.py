#!/usr/bin/env python3
"""Exercise the guest console protocol with deterministic recv boundaries."""

import importlib.util
import socket
import unittest
from pathlib import Path
from unittest.mock import patch


SCRIPT = Path(__file__).parents[1] / "bobr-agent-exec-guest.py"
SPEC = importlib.util.spec_from_file_location("bobr_agent_exec_guest", SCRIPT)
assert SPEC is not None and SPEC.loader is not None
guest = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(guest)

NONCE = "0123456789abcdef"
BEGIN = f"{NONCE}BEGIN".encode()
END = f"{NONCE}END:".encode()


class GuestExitStatusTests(unittest.TestCase):
    def receive(self, *chunks):
        with (
            patch.object(guest.secrets, "token_hex", return_value=NONCE),
            patch.object(guest.time, "sleep"),
            patch.object(guest.socket, "socket") as socket_cls,
        ):
            sock = socket_cls.return_value
            sock.recv.side_effect = chunks
            result = guest.run_locked("diag.sock", "true", 1.0)
            self.assertEqual(sock.recv.call_count, len(chunks))
            sock.close.assert_called_once_with()
            return result

    def test_fragmented_status(self):
        prefix = BEGIN + b"\noutput\n" + END
        for first, last, expected in [
            (b"", b"7\n", 7),
            (b"1", b"24\n", 124),
            (b"12", b"4\r\n", 124),
        ]:
            with self.subTest(first=first, last=last):
                self.assertEqual(self.receive(prefix + first, last), (expected, "output"))

    def test_split_utf8_and_crlf(self):
        self.assertEqual(
            self.receive(
                b"banner\r\n" + BEGIN + b"\r\n\xc3",
                b"\xa9\r\n" + END + b"0\r",
                b"\nprompt",
            ),
            (0, "é"),
        )

    def test_complete_response(self):
        self.assertEqual(self.receive(BEGIN + b"\n\n" + END + b"255\n"), (255, ""))

    def test_incomplete_status(self):
        for stop in (b"", socket.timeout()):
            with self.subTest(stop=stop):
                code, message = self.receive(BEGIN + b"\n" + END + b"12", stop)
                self.assertEqual(code, 4)
                self.assertIn("no complete response", message)

    def test_invalid_status(self):
        for status in (b"", b"bad", b"1_2", b"-1", b"256"):
            with self.subTest(status=status):
                code, _ = self.receive(BEGIN + b"\n" + END + status + b"\n0\n")
                self.assertEqual(code, 4)


if __name__ == "__main__":
    unittest.main()
