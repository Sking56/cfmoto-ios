import os
import subprocess
import time
import unittest
from unittest.mock import Mock, patch

from Tools import nav0_advertisement as nav


class AdvertisementTests(unittest.TestCase):
    def test_registration_resolution_and_cleanup(self):
        processes = [Mock(), Mock(), Mock()]
        for process in processes:
            process.poll.return_value = None
        checks = []

        def verify(process, matches, deadline):
            checks.append(process)
            host = "opencfmoto-nav-0123456789abcdef.local."
            if process is processes[0]:
                self.assertTrue(matches("Name now registered and active"))
                self.assertFalse(matches("registration failed"))
            elif process is processes[1]:
                self.assertTrue(matches("OpenCFMoto-NAV-ABC123 can be reached at " + host + ":10930"))
                self.assertFalse(matches("OpenCFMoto-NAV-ABC123 can be reached at other.local.:10930"))
            else:
                self.assertTrue(matches("Add 2 4 " + host + " 192.168.1.10 120"))
                self.assertFalse(matches("Rmv 2 4 " + host + " 192.168.1.10 120"))
                self.assertFalse(matches("Add 2 4 " + host + " 192.168.1.11 120"))

        with patch.object(nav.sys, "platform", "darwin"), \
                patch.object(nav.secrets, "token_hex", return_value="0123456789abcdef"), \
                patch.object(nav.subprocess, "Popen", side_effect=processes) as popen, \
                patch.object(nav, "_wait_for", side_effect=verify):
            with nav.advertise("192.168.1.10", "ABC123") as registration:
                self.assertIs(registration, processes[0])
                processes[0].terminate.assert_not_called()
                processes[1].terminate.assert_called_once()
                processes[2].terminate.assert_called_once()
            commands = [call.args[0] for call in popen.call_args_list]
        host = "opencfmoto-nav-0123456789abcdef.local."
        self.assertEqual(commands, [
            [nav._DNS_SD, "-P", "OpenCFMoto-NAV-ABC123", "_easyconn._tcp", "local.", "10930", host, "192.168.1.10"],
            [nav._DNS_SD, "-L", "OpenCFMoto-NAV-ABC123", "_easyconn._tcp", "local."],
            [nav._DNS_SD, "-G", "v4", host],
        ])
        self.assertEqual(checks, processes)
        processes[0].terminate.assert_called_once()

    def test_invalid_inputs_never_start_processes(self):
        with patch.object(nav.sys, "platform", "darwin"), patch.object(nav.subprocess, "Popen") as popen:
            for address, code in [("127.0.0.1", "ABC123"), ("8.8.8.8", "ABC123"),
                                  ("::1", "ABC123"), ("192.168.1.10", "abc123"),
                                  ("192.168.1.10", "ABC12"), ("192.168.1.10", "ABC12\n")]:
                with self.assertRaises(ValueError):
                    with nav.advertise(address, code):
                        self.fail("Invalid advertisement yielded")
            popen.assert_not_called()

    def test_failure_cleans_up_and_does_not_yield(self):
        registration, lookup = Mock(), Mock()
        registration.poll.return_value = lookup.poll.return_value = None
        with patch.object(nav.sys, "platform", "darwin"), \
                patch.object(nav.subprocess, "Popen", side_effect=[registration, lookup]), \
                patch.object(nav, "_wait_for", side_effect=[None, RuntimeError("resolution failed")]):
            with self.assertRaises(RuntimeError):
                with nav.advertise("10.0.0.2", "ABC123"):
                    self.fail("Unverified registration yielded")
        registration.terminate.assert_called_once()
        lookup.terminate.assert_called_once()

    def test_wait_for_complete_lines_and_timeout(self):
        read_fd, write_fd = os.pipe()
        with os.fdopen(read_fd, "rb", buffering=0) as stream:
            os.write(write_fd, b"unrelated\nready\n")
            os.close(write_fd)
            process = Mock(stdout=stream)
            nav._wait_for(process, lambda line: line == "ready", time.monotonic() + 1)
            with self.assertRaises(RuntimeError):
                nav._wait_for(process, lambda line: False, time.monotonic() + 1)

    def test_stop_kills_unresponsive_process(self):
        process = Mock()
        process.poll.return_value = None
        process.wait.side_effect = [subprocess.TimeoutExpired("dns-sd", 1), 0]
        nav._stop(process)
        process.terminate.assert_called_once()
        process.kill.assert_called_once()
        process.stdout.close.assert_called_once()


if __name__ == "__main__":
    unittest.main()
