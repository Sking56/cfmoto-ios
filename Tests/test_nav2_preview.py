"""Offline checks for optional NAV-0 preview plumbing."""
from pathlib import Path
import sys
import unittest
from unittest.mock import MagicMock, patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import verify_nav0 as nav


class PreviewTests(unittest.TestCase):
    def test_inspector_options_and_cleanup(self):
        for preview in (False, True):
            process = MagicMock()
            process.poll.side_effect = [None, 0]
            process.stdin.closed = False
            with patch.object(nav.subprocess, "Popen", return_value=process) as launch, \
                 patch.object(nav.os, "set_blocking"):
                inspector = nav.Inspector("inspector", preview=preview)
                self.assertEqual(launch.call_args.args[0],
                                 ["inspector", "--nav-0"] + (["--preview"] if preview else []))
                inspector.close()
            process.wait.assert_called_once_with(timeout=3)
            process.stdin.close.assert_called()
            process.stdout.close.assert_called_once()

    def test_preview_rejected_outside_lan(self):
        with self.assertRaises(ValueError):
            nav.receive(None, None, None, "live", 6, preview=True)

    def test_cli_requires_lan_for_preview(self):
        with patch.object(sys, "argv", ["verify_nav0.py", "--preview"]), \
             patch("sys.stderr"):
            with self.assertRaises(SystemExit) as error:
                nav.main()
        self.assertEqual(error.exception.code, 2)

    def test_finish_closes_input_and_checks_exit(self):
        inspector = nav.Inspector.__new__(nav.Inspector)
        inspector.process = MagicMock()
        inspector.process.wait.return_value = 2
        with self.assertRaises(nav.DecodeFailure):
            inspector.finish()
        inspector.process.stdin.close.assert_called_once()
        inspector.process.wait.assert_called_once_with(timeout=3)


if __name__ == "__main__":
    unittest.main()
