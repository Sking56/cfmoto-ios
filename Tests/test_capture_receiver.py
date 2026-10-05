"""Portable endpoint and bounded stream primitives; not TLS or phone proof."""
from pathlib import Path
import socket
import sys
import time
import unittest
from unittest.mock import patch
import contextlib
import io

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools/DashSimulator"))
from capture_receiver import display_code, exact, valid_host
from dash_simulator import require_startup_order


class ReceiverPrimitiveTests(unittest.TestCase):
    def test_only_explicit_private_ipv4_or_test_loopback(self):
        for host in ["10.0.0.1", "172.16.0.1", "172.31.0.1", "192.168.1.2"]:
            self.assertTrue(valid_host(host))
            self.assertFalse(valid_host(host, True))
        for host in ["localhost", "0.0.0.0", "8.8.8.8", "169.254.1.1", "172.32.1.1", "192.168.1.255", "192.168.1.0", "127.0.0.1", "::1"]:
            self.assertFalse(valid_host(host))
        self.assertTrue(valid_host("127.0.0.1", True))

    def test_exact_receive_fragmentation_eof_and_deadline(self):
        left, right = socket.socketpair()
        self.addCleanup(left.close); self.addCleanup(right.close)
        right.sendall(b"ABCD")
        self.assertEqual(exact(left, 3, time.monotonic() + 1), b"ABC")
        right.shutdown(socket.SHUT_WR)
        with self.assertRaises(EOFError):
            exact(left, 4, time.monotonic() + 1)
        with self.assertRaises(TimeoutError):
            exact(left, 1, time.monotonic() - 1)

    def test_startup_order_is_not_merely_nal_membership(self):
        require_startup_order([7, 8, 6, 5])
        for types in [[8, 7, 5], [5, 7, 8], [7, 5, 8], [7, 8, 1, 5], [7, 5], [8, 5], [1]]:
            with self.assertRaises((ValueError, AssertionError)):
                require_startup_order(types)

    def test_secret_display_has_no_stdout_fallback_without_terminal(self):
        output = io.StringIO()
        with contextlib.redirect_stdout(output), contextlib.redirect_stderr(output), patch("builtins.open", side_effect=OSError("No terminal")):
            with self.assertRaises(OSError):
                display_code("invented-test-code")
        self.assertEqual(output.getvalue(), "")


if __name__ == "__main__":
    unittest.main()
