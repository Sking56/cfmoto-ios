"""Independent peer checks; Swift socket integration is Tools/verify_gate1.py."""
import importlib.util
from pathlib import Path
import socket
import struct
import subprocess
import sys
import signal
from unittest.mock import Mock
import unittest
from unittest.mock import patch

ROOT = Path(__file__).resolve().parents[1]
spec = importlib.util.spec_from_file_location("dash_simulator", ROOT / "Tools/DashSimulator/dash_simulator.py")
dash = importlib.util.module_from_spec(spec)
spec.loader.exec_module(dash)

sys.path.insert(0, str(ROOT / "Tools"))
import verify_recovery as recovery


class RecoveryVerifierTests(unittest.TestCase):
    def test_markers_require_each_scenario_once_and_success(self):
        lines = [f"PASS: recovery loopback scenario={name}" for name in recovery.SCENARIOS]
        self.assertIn("timeout", recovery.SCENARIOS)
        recovery.require_pass_markers(0, "\n".join(lines))
        for code, output in [(1, "\n".join(lines)), (0, "\n".join(lines[:-1])),
                             (0, "\n".join(lines + [lines[0]])),
                             (0, "\n".join(lines[:-1] + [lines[-1] + "-extra"]))]:
            with self.assertRaises(RuntimeError):
                recovery.require_pass_markers(code, output)

    def test_timeout_kills_only_owned_group_and_preserves_output(self):
        process = Mock(pid=12345)
        process.communicate.side_effect = [
            subprocess.TimeoutExpired("swift", 300, output=b"partial"), ("partial output", None)]
        with patch.object(recovery.subprocess, "Popen", return_value=process) as spawn, \
             patch.object(recovery.os, "killpg") as kill, patch("builtins.print") as output:
            with self.assertRaisesRegex(RuntimeError, "timed out"):
                recovery.run_swift_tests(["swift", "test"], {})
        self.assertTrue(spawn.call_args.kwargs["start_new_session"])
        kill.assert_called_once_with(12345, signal.SIGKILL)
        self.assertEqual([c.kwargs["timeout"] for c in process.communicate.call_args_list], [300, 5])
        output.assert_called_once_with("partial output", end="")

    def test_interrupt_cleans_owned_group_and_propagates(self):
        process = Mock(pid=12345)
        process.communicate.side_effect = [KeyboardInterrupt(), ("", None)]
        with patch.object(recovery.subprocess, "Popen", return_value=process), \
             patch.object(recovery.os, "killpg") as kill:
            with self.assertRaises(KeyboardInterrupt):
                recovery.run_swift_tests(["swift", "test"], {})
        kill.assert_called_once_with(12345, signal.SIGKILL)
        process.communicate.assert_called_with(timeout=5)
        process.stdout.close.assert_called_once()

    def test_timeout_cleanup_is_bounded_when_pipe_remains_open(self):
        process = Mock(pid=12345)
        process.communicate.side_effect = [
            subprocess.TimeoutExpired("swift", 300),
            subprocess.TimeoutExpired("swift", 5, output=b"partial")]
        process.wait.side_effect = subprocess.TimeoutExpired("swift", 5)
        with patch.object(recovery.subprocess, "Popen", return_value=process), \
             patch.object(recovery.os, "killpg"), patch("builtins.print"):
            with self.assertRaisesRegex(RuntimeError, "timed out"):
                recovery.run_swift_tests(["swift", "test"], {})
        process.wait.assert_called_once_with(timeout=5)


class DashSimulatorTests(unittest.TestCase):
    def test_recovery_requires_split_loopback(self):
        for changes in ({"bind": "0.0.0.0"}, {"phone": "127.0.0.2"},
                        {"nk_route": "control"}, {"dashboard": False},
                        {"video": False}, {"listener": None}, {"fault": "disconnect"}):
            args = dict(bind="127.0.0.1", phone="127.0.0.1", ports=[1, 2, 3, 4],
                        dashboard=True, video=True, nk_route="split",
                        recovery="stall", listener=object())
            args.update(changes)
            with self.assertRaisesRegex(dash.PeerError, "split loopback"):
                dash.run(**args)

    def stall_fixture(self, duration, heartbeats):
        pairs = [self.pair() for _ in range(4)]
        peers, channels = zip(*pairs)
        peers[0].sendall(heartbeats)
        clock = [0]
        def ready(active, _write, _error, _timeout):
            clock[0] += 1
            if clock[0] >= duration:
                for peer in peers:
                    peer.shutdown(socket.SHUT_WR)
                return list(active), [], []
            if clock[0] <= heartbeats.count(dash.pxc(0x70000000)):
                return [channels[0]], [], []
            return [], [], []
        return peers, channels, clock, ready

    def test_stall_requires_time_and_heartbeat_replies(self):
        heartbeat = dash.pxc(0x70000000)
        for duration, count, valid in [(2, 0, False), (10, 1, False), (10, 2, True)]:
            peers, channels, clock, ready = self.stall_fixture(duration, heartbeat * count)
            with patch.object(dash.time, "monotonic", side_effect=lambda: clock[0]), \
                 patch.object(dash.select, "select", side_effect=ready):
                if valid:
                    dash.serve_stall(*channels)
                else:
                    with self.assertRaises(dash.PeerError):
                        dash.serve_stall(*channels)
            for _ in range(count):
                dash.expect(peers[0], "pxc", 0x70000001)

    def test_stall_rejects_invalid_and_truncated_heartbeats(self):
        for payload in (dash.pxc(123), dash.pxc(0x70000000)[:9]):
            peers, channels, _, _ = self.stall_fixture(10, b"")
            peers[0].sendall(payload)
            peers[0].shutdown(socket.SHUT_WR)
            with self.assertRaises(dash.PeerError):
                dash.serve_stall(*channels)

    def test_timeout_retry_validates_wake_and_sends_no_reply(self):
        peer, wake = self.pair()
        peer.sendall(dash.pxc(0x70000010, dash.json_body({
            "phoneType": "Android", "packageName": "com.cfmoto.cfmotointernational"
        })))
        peer.shutdown(socket.SHUT_WR)
        listener = Mock()
        listener.getsockname.return_value = ("127.0.0.1", 1234)
        listener.accept.return_value = (wake, ("127.0.0.1", 5678))
        result = dash.run("127.0.0.1", "127.0.0.1", [1234, 1235, 1236, 1237],
                          dashboard=True, video=True, nk_route="split",
                          recovery="timeout", attempt=2, listener=listener)
        self.assertEqual(result, 0)
        self.assertEqual(peer.recv(1), b"")

    def test_endurance_is_limited_to_split_dashboard_loopback(self):
        for host, route, minutes in [("0.0.0.0", "split", 30), ("127.0.0.1", "control", 1),
                                     ("127.0.0.1", "split", 31)]:
            with self.assertRaises(dash.PeerError):
                dash.run(host, "127.0.0.1", [], dashboard=True, video=True, nk_route=route, minutes=minutes)

    def pair(self):
        sender, receiver = socket.socketpair()
        self.addCleanup(sender.close)
        self.addCleanup(receiver.close)
        receiver.settimeout(1)
        return sender, receiver

    def test_independent_literal_goldens_and_reserved_token_preservation(self):
        self.assertEqual(dash.pxc(0x10000).hex(), "00000100100000001000010000000000")
        self.assertEqual(dash.media(64).hex(), "4000000000000000")
        sender, receiver = self.pair()
        sender.sendall(dash.pxc(0x87654321, b"unknown", reserved=9))
        self.assertEqual(dash.read_pxc(receiver), (0x87654321, b"unknown", 9))
        sender.sendall(dash.media(-1, b"x", token=-42))
        self.assertEqual(dash.read_media(receiver), (-1, b"x", -42))

    def test_coalesced_messages_and_partial_eof(self):
        sender, receiver = self.pair()
        sender.sendall(dash.pxc(1) + dash.pxc(2, b"body"))
        self.assertEqual(dash.read_pxc(receiver), (1, b"", 0))
        self.assertEqual(dash.read_pxc(receiver), (2, b"body", 0))
        sender.sendall(dash.media(17, b"123")[:-1])
        sender.shutdown(socket.SHUT_WR)
        with self.assertRaisesRegex(dash.PeerError, "EOF"):
            dash.read_media(receiver)

    def test_rejects_lengths_and_checksum_before_reading_body(self):
        for command, total, checksum in [(1, 15, 1 ^ 15), (1, 0xffffffff, 1 ^ 0xffffffff), (1, 16, 0)]:
            sender, receiver = self.pair()
            sender.sendall(struct.pack("<IIII", command, total, checksum, 0))
            with self.assertRaises(dash.PeerError):
                dash.read_pxc(receiver)

    def test_request_reply_shape_checks_token_and_command(self):
        sender, receiver = self.pair()
        sender.sendall(dash.media(65, token=1))
        with self.assertRaises(dash.PeerError):
            dash.expect(receiver, "media", 65)
        sender.sendall(dash.pxc(0x10002))
        with self.assertRaises(dash.PeerError):
            dash.expect(receiver, "pxc", 0x10001)

    def test_encoders_enforce_local_frame_limits(self):
        self.assertEqual(len(dash.pxc(1, b"x" * (1024 * 1024 - 16))), 1024 * 1024)
        with self.assertRaises(dash.PeerError):
            dash.pxc(1, b"x" * (1024 * 1024 - 15))
        self.assertEqual(len(dash.media(1, b"x" * 65535)), 65543)
        with self.assertRaises(dash.PeerError):
            dash.media(1, b"x" * 65536)

    def test_fault_observer_rejects_any_reply_then_accepts_eof(self):
        sender, receiver = self.pair()
        sender.sendall(b"x")
        with self.assertRaises(dash.PeerError):
            dash.expect_closed(receiver)
        sender.shutdown(socket.SHUT_WR)
        dash.expect_closed(receiver)

    def test_raw_video_literal_length_and_startup_types(self):
        sender, receiver = self.pair()
        body = bytes.fromhex("000000016701000000016802000000016503")
        packet = struct.pack("<I", len(body)) + body
        sender.sendall(packet)
        self.assertEqual(dash.read_video(receiver), (packet, [7, 8, 5]))

    def test_raw_video_rejects_header_limits_partial_eof_and_non_annex_b(self):
        for packet in [struct.pack("<I", 0), struct.pack("<I", 1024 * 1024 + 1),
                       struct.pack("<I", 5) + b"\x00\x00", struct.pack("<I", 4) + b"abcd"]:
            sender, receiver = self.pair()
            sender.sendall(packet); sender.shutdown(socket.SHUT_WR)
            with self.assertRaises(dash.PeerError):
                dash.read_video(receiver)


if __name__ == "__main__":
    unittest.main()
