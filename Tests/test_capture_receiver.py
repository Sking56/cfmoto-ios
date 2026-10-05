"""Portable endpoint and bounded stream primitives; not TLS or phone proof."""
from pathlib import Path
import socket
import sys
import time
import unittest
from unittest.mock import MagicMock, patch
import contextlib
import io
import json
import ssl
import subprocess

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools/DashSimulator"))
from capture_receiver import CaptureDurationExpired, CaptureServer, PreviewClosed, display_code, exact, main, valid_host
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

    def duration_stream(self, tail=b"", initial_frame=True):
        left, peer = socket.socketpair()
        self.addCleanup(left.close); self.addCleanup(peer.close)
        server = CaptureServer.__new__(CaptureServer)
        server.listener = MagicMock(); server.context = MagicMock(); server.token = b"x" * 16
        raw = MagicMock(); server.listener.accept.return_value = (raw, None)
        server.context.wrap_socket.return_value = left
        peer.sendall(b"CPR1" + server.token + (b"\x01\0\0\0a" if initial_frame else b"") + tail)
        process = MagicMock(); process.wait.return_value = 0; process.poll.return_value = 0
        process.stdin.closed = False
        process.stdin.close.side_effect = lambda: setattr(process.stdin, "closed", True)
        for target, options in [("subprocess.Popen", {"return_value": process}), ("os.set_blocking", {}),
                                ("write_pipe", {}),
                                ("read_line", {"return_value": b'{"decoded":1,"width":800,"height":384}\n'})]:
            patcher = patch("capture_receiver." + target, **options)
            patcher.start(); self.addCleanup(patcher.stop)
        return server, raw, peer, process

    def test_duration_expiry_between_frames_stops_cleanly_after_valid_decode(self):
        server, raw, peer, process = self.duration_stream()
        self.assertEqual(server.run("invented", duration=0.2),
                         {"result": "PASS", "decoded": 1, "width": 800, "height": 384})
        self.assertEqual(peer.recv(64), b"RDY1NEXTNEXTSTOP")
        raw.close.assert_called_once(); process.stdin.close.assert_called_once(); process.stdout.close.assert_called_once()
        process.wait.assert_called_once_with(timeout=10); process.kill.assert_not_called()

    def test_duration_expiry_preserves_partial_header_and_body_failures(self):
        for tail, stage, received in [(b"\x01\0", "media_header", 2), (b"\x02\0\0\0a", "media_body", 1)]:
            with self.subTest(stage=stage):
                server, raw, peer, process = self.duration_stream(tail)
                process.poll.return_value = None
                with self.assertRaises(CaptureDurationExpired) as caught:
                    server.run("invented", duration=0.2)
                self.assertEqual(caught.exception.received_bytes, received)
                self.assertEqual(server.stage, stage); self.assertEqual(server.decoded, 1)
                self.assertEqual(server.failure_report(caught.exception)["reason"], "timeout")
                self.assertEqual(peer.recv(64), b"RDY1NEXTNEXT")
                raw.close.assert_called_once(); process.stdin.close.assert_called_once(); process.stdout.close.assert_called_once()
                process.kill.assert_called_once(); process.wait.assert_called_once_with(timeout=10)

    def test_duration_expiry_without_decoded_frames_remains_stopped(self):
        server, raw, peer, process = self.duration_stream(initial_frame=False)
        with self.assertRaises(CaptureDurationExpired) as caught:
            server.run("invented", duration=0.2)
        self.assertEqual(caught.exception.received_bytes, 0)
        self.assertEqual(server.stage, "media_header"); self.assertEqual(server.decoded, 0)
        self.assertEqual(peer.recv(64), b"RDY1NEXT")
        raw.close.assert_called_once(); process.stdout.close.assert_called_once()

    def test_duration_completion_requires_successful_decoder_finish(self):
        server, raw, peer, process = self.duration_stream()
        process.wait.return_value = 1
        with self.assertRaises(ValueError):
            server.run("invented", duration=0.2)
        self.assertEqual(server.stage, "decoder_finish"); self.assertEqual(server.decoded, 1)
        self.assertEqual(peer.recv(64), b"RDY1NEXTNEXTSTOP")
        raw.close.assert_called_once(); process.stdin.close.assert_called_once(); process.stdout.close.assert_called_once()

    def test_duration_completion_stop_send_failure_is_not_pass(self):
        server, raw, peer, process = self.duration_stream()
        connection = MagicMock(); connection.__enter__.return_value = connection
        server.context.wrap_socket.return_value = connection
        connection.sendall.side_effect = [None, None, None, TimeoutError("invented-private-error")]
        process.poll.return_value = None
        with patch("capture_receiver.exact", side_effect=[b"CPR1" + server.token, b"\x01\0\0\0", b"a", CaptureDurationExpired(0)]):
            with self.assertRaises(TimeoutError) as caught:
                server.run("invented")
        self.assertNotIsInstance(caught.exception, CaptureDurationExpired)
        self.assertEqual(server.stage, "receiver_stop"); self.assertEqual(server.decoded, 1)
        self.assertEqual(connection.sendall.call_args_list[-1].args, (b"STOP",))
        raw.close.assert_called_once(); process.stdin.close.assert_called_once(); process.stdout.close.assert_called_once()
        process.kill.assert_called_once(); process.wait.assert_called_once_with(timeout=10)

    def test_duration_completion_decoder_finish_timeout_is_not_pass(self):
        server, raw, peer, process = self.duration_stream()
        process.wait.side_effect = [subprocess.TimeoutExpired("invented-private-error", 10), 0]
        process.poll.return_value = None
        with self.assertRaises(subprocess.TimeoutExpired) as caught:
            server.run("invented", duration=0.2)
        self.assertEqual(server.stage, "decoder_finish"); self.assertEqual(server.decoded, 1)
        self.assertEqual(server.failure_report(caught.exception)["reason"], "decoder_process")
        raw.close.assert_called_once(); process.stdin.close.assert_called_once(); process.stdout.close.assert_called_once()
        process.kill.assert_called_once(); self.assertEqual(process.wait.call_count, 2)

    def test_preview_close_at_duration_boundary_is_not_pass(self):
        server, raw, peer, process = self.duration_stream()
        process.poll.side_effect = [None, None, 2, 2]
        process.wait.return_value = 2
        with self.assertRaises(PreviewClosed):
            server.run("invented", duration=0.2, preview=True)
        self.assertEqual(server.decoded, 1)
        raw.close.assert_called_once(); process.stdout.close.assert_called_once()

    def test_exact_distinguishes_absolute_duration_from_earlier_idle_timeout(self):
        for deadline, clock, expired in [(1, [0, 1], True), (30, [0], False), (30, [0, 31], False), (1, [0, 0.5], False)]:
            with self.subTest(deadline=deadline, clock=clock):
                connection = MagicMock(); connection.recv.side_effect = TimeoutError("invented-private-error")
                with patch("capture_receiver.time.monotonic", side_effect=clock):
                    with self.assertRaises(TimeoutError) as caught:
                        exact(connection, 4, deadline)
                self.assertEqual(isinstance(caught.exception, CaptureDurationExpired), expired)
                connection.settimeout.assert_called_once_with(min(10, deadline))
                if expired:
                    self.assertEqual(caught.exception.received_bytes, 0)

    def test_exact_duration_after_fragment_retains_only_byte_count(self):
        connection = MagicMock(); connection.recv.side_effect = [b"A", TimeoutError("invented-private-error")]
        with patch("capture_receiver.time.monotonic", side_effect=[0, 0, 1]):
            with self.assertRaises(CaptureDurationExpired) as caught:
                exact(connection, 4, 1)
        self.assertEqual(caught.exception.received_bytes, 1)
        self.assertEqual(str(caught.exception), "Capture duration expired")

    def test_early_idle_timeout_after_decoded_media_is_not_duration_completion(self):
        server, raw, peer, process = self.duration_stream()
        with patch("capture_receiver.exact", side_effect=[b"CPR1" + server.token, b"\x01\0\0\0", b"a", TimeoutError()]):
            with self.assertRaises(TimeoutError) as caught:
                server.run("invented")
        self.assertNotIsInstance(caught.exception, CaptureDurationExpired)
        self.assertEqual(server.stage, "media_header"); self.assertEqual(server.decoded, 1)
        raw.close.assert_called_once(); process.stdout.close.assert_called_once()

    def test_authentication_duration_expiry_is_not_completion(self):
        server, raw, peer, process = self.duration_stream()
        with patch("capture_receiver.exact", side_effect=CaptureDurationExpired(0)):
            with self.assertRaises(CaptureDurationExpired):
                server.run("invented")
        self.assertEqual(server.stage, "authentication"); self.assertEqual(server.decoded, 0)
        raw.close.assert_called_once()

    def test_decoder_duration_expiry_is_not_completion(self):
        for target, stage in [("write_pipe", "decoder_write"), ("read_line", "decoder_read")]:
            with self.subTest(stage=stage):
                server, raw, peer, process = self.duration_stream()
                with patch("capture_receiver." + target, side_effect=CaptureDurationExpired(0)):
                    with self.assertRaises(CaptureDurationExpired):
                        server.run("invented")
                self.assertEqual(server.stage, stage); self.assertEqual(server.decoded, 0)
                raw.close.assert_called_once(); process.stdout.close.assert_called_once()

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

    def test_failure_report_uses_categories_counts_and_time_not_exception_text(self):
        server = CaptureServer.__new__(CaptureServer)
        server.stage = "media_header"; server.decoded = 17; server.started_at = 10
        secret = "invented-private-code-and-location"
        cases = [(ssl.SSLError(secret), "tls_error"), (TimeoutError(secret), "timeout"), (CaptureDurationExpired(2), "timeout"),
                 (EOFError(secret), "peer_stopped"), (subprocess.TimeoutExpired(secret, 1), "decoder_process"),
                 (ValueError(secret), "invalid_data"), (OSError(secret), "io_error"), (PreviewClosed(secret), "preview_closed")]
        with patch("capture_receiver.time.monotonic", return_value=11.23456):
            for error, reason in cases:
                report = server.failure_report(error)
                self.assertEqual(report, {"result": "STOPPED", "stage": "media_header", "reason": reason,
                                          "decoded": 17, "elapsed_seconds": 1.235})
                self.assertNotIn(secret, json.dumps(report))

    def test_cli_stopped_outputs_sanitized_report_and_closes_receiver(self):
        server = CaptureServer.__new__(CaptureServer)
        server.stage = "media_header"; server.decoded = 3; server.started_at = 10
        server.code = "invented-private-receiver-code"
        output = io.StringIO()
        with patch.object(server, "run", side_effect=EOFError(server.code)), patch.object(server, "close") as close, \
             patch("capture_receiver.CaptureServer", return_value=server), patch("capture_receiver.display_code"), \
             patch("capture_receiver.time.monotonic", return_value=12), \
             patch.object(sys, "argv", ["capture_receiver.py", "--host", "192.168.1.2", "--inspector", "invented", "--show-code"]), \
             contextlib.redirect_stdout(output), contextlib.redirect_stderr(output):
            self.assertEqual(main(), 1)
        close.assert_called_once()
        self.assertNotIn(server.code, output.getvalue())
        self.assertEqual(json.loads(output.getvalue().splitlines()[-1]),
                         {"result": "STOPPED", "stage": "media_header", "reason": "peer_stopped", "decoded": 3, "elapsed_seconds": 2})

    def test_cli_pass_output_is_unchanged(self):
        server = CaptureServer.__new__(CaptureServer)
        server.code = "invented-private-receiver-code"
        result = {"result": "PASS", "decoded": 227, "width": 800, "height": 384}
        output = io.StringIO()
        with patch.object(server, "run", return_value=result), patch.object(server, "close") as close, \
             patch("capture_receiver.CaptureServer", return_value=server), patch("capture_receiver.display_code"), \
             patch.object(sys, "argv", ["capture_receiver.py", "--host", "192.168.1.2", "--inspector", "invented", "--show-code"]), \
             contextlib.redirect_stdout(output):
            self.assertEqual(main(), 0)
        close.assert_called_once()
        self.assertEqual(json.loads(output.getvalue().splitlines()[-1]), result)
        self.assertNotIn(server.code, output.getvalue())

    def test_preview_is_explicit_and_never_enables_fixture_output(self):
        server = CaptureServer.__new__(CaptureServer)
        with self.assertRaises(ValueError):
            server.run("invented", preview=True, synthetic_fixture=True)
        server.code = "invented-private-receiver-code"
        output = io.StringIO()
        with patch.object(server, "run", return_value={"result": "PASS", "decoded": 12, "width": 800, "height": 384}) as run, \
             patch.object(server, "close"), patch("capture_receiver.CaptureServer", return_value=server), \
             patch("capture_receiver.display_code"), contextlib.redirect_stdout(output), \
             patch.object(sys, "argv", ["capture_receiver.py", "--host", "192.168.1.2", "--inspector", "invented", "--show-code", "--preview"]):
            self.assertEqual(main(), 0)
        run.assert_called_once_with(Path("invented"), duration=30, preview=True)
        self.assertIn("displayed live on this Mac, never recorded", output.getvalue())
        self.assertNotIn(server.code, output.getvalue())

    def test_preview_close_during_decoder_read_closes_media_and_process_pipes(self):
        server = CaptureServer.__new__(CaptureServer)
        server.listener = MagicMock(); server.context = MagicMock(); server.token = b"x" * 16
        raw = MagicMock(); server.listener.accept.return_value = (raw, None)
        process = MagicMock(); process.poll.side_effect = [None, 2]; process.wait.return_value = 2
        process.stdin.closed = False
        with patch("capture_receiver.subprocess.Popen", return_value=process) as launch, \
             patch("capture_receiver.os.set_blocking"), patch("capture_receiver.write_pipe"), \
             patch("capture_receiver.exact", side_effect=[b"CPR1" + server.token, b"\x01\0\0\0", b"a"]), \
             patch("capture_receiver.read_line", side_effect=EOFError("invented-private-error")):
            with self.assertRaises(PreviewClosed):
                server.run("invented", preview=True)
        self.assertEqual(launch.call_args.args[0], ["invented", "--capture", "--preview"])
        self.assertEqual(server.stage, "decoder_read")
        self.assertEqual(server.decoded, 0)
        raw.close.assert_called_once(); process.stdin.close.assert_called_once(); process.stdout.close.assert_called_once()
        process.kill.assert_not_called()

    def test_cli_preview_close_is_stopped_not_pass(self):
        server = CaptureServer.__new__(CaptureServer)
        server.stage = "decoder_read"; server.decoded = 4; server.started_at = time.monotonic()
        server.code = "invented-private-receiver-code"
        output = io.StringIO()
        with patch.object(server, "run", side_effect=PreviewClosed(server.code)), patch.object(server, "close") as close, \
             patch("capture_receiver.CaptureServer", return_value=server), patch("capture_receiver.display_code"), \
             patch.object(sys, "argv", ["capture_receiver.py", "--host", "192.168.1.2", "--inspector", "invented", "--show-code", "--preview"]), \
             contextlib.redirect_stdout(output):
            self.assertEqual(main(), 1)
        close.assert_called_once()
        self.assertNotIn(server.code, output.getvalue())
        report = json.loads(output.getvalue().splitlines()[-1])
        self.assertEqual(report["reason"], "preview_closed"); self.assertEqual(report["decoded"], 4)


if __name__ == "__main__":
    unittest.main()
