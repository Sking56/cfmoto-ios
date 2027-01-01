"""Portable checks for NAV-0 freshness and receiver safeguards."""
import ipaddress
from contextlib import redirect_stdout
import io
from pathlib import Path
import socket
import sys
import unittest
from unittest.mock import MagicMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import verify_nav0 as nav


class NavTests(unittest.TestCase):
    def test_freshness_uses_pixels_and_elapsed_time(self):
        track = nav.Freshness()
        for i in range(20):
            track.observe(i + 1, i / 10)
        track.fresh(2)
        for i in range(160):
            track.observe(20, 2 + i / 10)
        with self.assertRaises(nav.StaleVideo):
            track.fresh(18)
        track.freeze(18)
        self.assertEqual(track.summary(18)["repeats"], 160)
        with self.assertRaises(nav.StaleVideo):
            track.freeze(16)
        with self.assertRaises(nav.StaleVideo):
            track.observe(19, 19)

    def test_repeats_and_invalid_counters_cannot_pass(self):
        track = nav.Freshness()
        for i in range(100):
            track.observe(1, i / 10)
        with self.assertRaises(nav.StaleVideo):
            track.fresh(10)
        with self.assertRaises(nav.StaleVideo):
            track.freeze(20)
        for value in (0, True, -1, 2**32, "1"):
            with self.assertRaises(nav.DecodeFailure):
                track.observe(value, 11)

    def test_private_bind_rejects_public_loopback_and_ipv6(self):
        self.assertEqual(str(nav.private_address("10.1.2.3")), "10.1.2.3")
        for address in ("127.0.0.1", "8.8.8.8", "169.254.1.2", "::1", "localhost"):
            with self.assertRaises(ValueError):
                nav.private_address(address)

    def test_wifi_subnet_is_preserved(self):
        outputs = [
            MagicMock(stdout="Hardware Port: Wi-Fi\nDevice: en0\n"),
            MagicMock(stdout="inet 10.0.1.10 netmask 0xfffffe00 broadcast 10.0.1.255"),
        ]
        with patch.object(nav.subprocess, "run", side_effect=outputs) as run:
            network = nav.local_network(ipaddress.ip_address("10.0.1.10"))
        self.assertEqual(str(network), "10.0.0.0/23")
        self.assertEqual(run.call_args.args[0], ["/sbin/ifconfig", "en0"])

    def test_untrusted_wake_rejected_before_callbacks(self):
        for remote, network in [
            ("192.168.1.2", None),
            ("10.0.2.1", ipaddress.ip_network("10.0.0.0/23")),
            ("8.8.8.8", ipaddress.ip_network("0.0.0.0/0")),
        ]:
            listener = MagicMock()
            listener.accept.return_value = (MagicMock(), (remote, 1234))
            with nav.ExitStack() as stack, patch.object(nav.socket, "create_connection") as connect:
                with self.assertRaises(nav.PeerError):
                    nav.handshake(listener, [1, 2, 3, 4], stack, network)
                connect.assert_not_called()

    def run_receiver(self, mode, counter, seconds, gate=None):
        clock = [0.0]
        stream, ctrl, data, inspector = MagicMock(), MagicMock(), MagicMock(), MagicMock()
        def sleep(delay):
            clock[0] += delay
        inspector.decode.side_effect = lambda _: counter(clock[0])
        probe = MagicMock()
        probe.poll.return_value = None
        probe.returncode = 0
        probe.communicate.return_value = ('{"reason":"connectionLost"}', None)
        with patch.object(nav.time, "monotonic", side_effect=lambda: clock[0]), \
             patch.object(nav.time, "sleep", side_effect=sleep), \
             patch.object(nav, "handshake", return_value=(stream, ctrl, data)), \
             patch.object(nav, "Inspector", return_value=inspector), \
             patch.object(nav.select, "select", return_value=([], [], [])), \
             patch.object(nav, "read_video", return_value=(b"packet", [7, 8, 5])):
            result = nav.receive(None, [], None, mode, seconds, gate=gate,
                                 probe=probe if mode == "disconnect" else None)
        if mode == "disconnect":
            probe.wait.assert_called_once_with(timeout=10)
            probe.communicate.assert_not_called()
        inspector.finish.assert_called_once()
        return result, stream

    def test_live_freeze_and_abort_controls(self):
        advancing = lambda t: int(t * 10 + 0.0001) + 1
        live, stream = self.run_receiver("live", advancing, 6)
        self.assertGreater(live["advances"], 40)
        stream.setsockopt.assert_not_called()
        frozen, _ = self.run_receiver("freeze", lambda t: min(advancing(t), 20), 18)
        self.assertGreater(frozen["longest_gap_ms"], 15000)
        aborted, stream = self.run_receiver("disconnect", advancing, 3)
        self.assertGreater(aborted["advances"], 10)
        stream.setsockopt.assert_called_once_with(socket.SOL_SOCKET, socket.SO_LINGER, nav.struct.pack("ii", 1, 0))
        stream.close.assert_called_once()
        stream.sendall.assert_called()

    def test_stale_or_short_freeze_cannot_pass(self):
        advancing = lambda t: int(t * 10 + 0.0001) + 1
        with self.assertRaises(nav.StaleVideo):
            self.run_receiver("live", lambda t: min(advancing(t), 15), 8)
        with self.assertRaises(nav.StaleVideo):
            self.run_receiver("freeze", lambda t: min(advancing(t), 20), 10)
        with self.assertRaises(nav.StaleVideo):
            self.run_receiver("freeze", advancing, 18)
        with self.assertRaises(nav.DecodeFailure):
            self.run_receiver("live", lambda _: 0, 6)

    def test_freeze_requires_continuous_trailing_arrivals(self):
        track = nav.Freshness()
        for i in range(20):
            track.observe(i + 1, i / 10)
        for i in range(80):
            track.observe(20, 2 + i / 10)
        for i in range(160):
            track.observe(20, 13 + i / 10)
        with self.assertRaises(nav.StaleVideo):
            track.freeze(29)
        continuous = nav.Freshness()
        for i in range(20):
            continuous.observe(i + 1, i / 10)
        for i in range(160):
            continuous.observe(20, 2 + i / 10)
        continuous.freeze(18)
        with self.assertRaises(nav.StaleVideo):
            continuous.freeze(20)

    def test_transport_timeout_and_decode_failure_are_distinct(self):
        for error, expected in [(socket.timeout(), nav.TransportSilence),
                                (ConnectionResetError(), nav.Disconnected),
                                (nav.PeerError("bad packet"), nav.DecodeFailure)]:
            with patch.object(nav, "handshake", return_value=(MagicMock(), MagicMock(), MagicMock())), \
                 patch.object(nav, "Inspector", return_value=MagicMock()), \
                 patch.object(nav.select, "select", return_value=([], [], [])), \
                 patch.object(nav, "read_video", side_effect=error):
                with self.assertRaises(expected):
                    nav.receive(None, [], None, "live", 6)

    def test_after_lock_measures_full_span_after_confirmation(self):
        class Gate:
            ready_at = None
            confirmed = False
            def ready(self, now):
                self.ready_at = now
            def poll(self, now):
                if self.ready_at is not None and now - self.ready_at >= 2:
                    self.confirmed = True
        with redirect_stdout(io.StringIO()) as output:
            result, _ = self.run_receiver("lan", lambda t: int(t * 10 + 0.0001) + 1, 5, Gate())
        self.assertGreaterEqual(result["decoded_span_ms"], 5000)
        self.assertIn('"event": "measurement_started"', output.getvalue())

    def test_lock_gate_timeout_and_confirmation(self):
        gate = nav.LockGate(42)
        gate.ready_at = 10
        with self.assertRaises(nav.PeerError):
            gate.poll(100)
        with patch.object(nav.select, "select", return_value=([42], [], [])), \
             patch.object(nav.os, "read", return_value=b"\n"):
            gate.poll(11)
        self.assertTrue(gate.confirmed)


if __name__ == "__main__":
    unittest.main()
