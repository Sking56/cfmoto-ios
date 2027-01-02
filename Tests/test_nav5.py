"""Offline negative controls for NAV-5 summary validation."""
import io
import json
from pathlib import Path
import subprocess
import sys
import unittest
from contextlib import redirect_stderr, redirect_stdout
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import verify_nav5 as nav


def summary(scenario):
    off_route = int(scenario in ("missed-turn", "offline", "gps-loss", "parking", "rejoin"))
    wrong_way = int(scenario == "wrong-way")
    waiting = int(scenario == "gps-loss")
    return dict(result="PASS", scenario=scenario, frames=100,
                requests=int(scenario != "parking"),
                replacements=int(scenario in nav.REPLACEMENTS),
                off_route=off_route, wrong_way=wrong_way, waiting=waiting,
                join=int(scenario == "parking"), tracking=100 - off_route - wrong_way - waiting,
                unavailable=scenario == "offline", restored=scenario in nav.REPLACEMENTS,
                final_tracking=True)


class Nav5Tests(unittest.TestCase):
    def test_all_scenarios(self):
        for scenario in nav.SCENARIOS:
            value = summary(scenario)
            self.assertEqual(nav.validate(json.dumps(value), scenario), value)

    def test_rejects_malformed_multiple_and_duplicate_json(self):
        good = json.dumps(summary("rejoin"))
        for raw in ("", "private diagnostic", good + good, "[]",
                    good[:-1] + ', "frames": 100}'):
            with self.subTest(raw=raw), self.assertRaises(nav.ValidationError):
                nav.validate(raw, "rejoin")

    def test_rejects_fields_and_types(self):
        base = summary("rejoin")
        for changes in ({"extra": 1}, {"result": "FAIL"}, {"scenario": "offline"},
                        {"frames": True}, {"tracking": "10"}, {"waiting": -1},
                        {"join": 1.5}, {"unavailable": 0}, {"restored": None},
                        {"final_tracking": False}, {"frames": 0}, {"tracking": 0}):
            with self.subTest(changes=changes), self.assertRaises(nav.ValidationError):
                nav.validate(json.dumps({**base, **changes}), "rejoin")
        del base["wrong_way"]
        with self.assertRaises(nav.ValidationError):
            nav.validate(json.dumps(base), "rejoin")

    def test_rejects_missing_scenario_evidence(self):
        cases = [("missed-turn", "restored", False), ("wrong-way", "replacements", 0),
                 ("offline", "unavailable", False), ("gps-loss", "waiting", 0),
                 ("parking", "join", 0), ("parking", "requests", 1),
                 ("rejoin", "off_route", 0), ("rejoin", "requests", 2),
                 ("offline", "replacements", 1)]
        for scenario, key, value in cases:
            with self.subTest(scenario=scenario, key=key), self.assertRaises(nav.ValidationError):
                nav.validate(json.dumps({**summary(scenario), key: value}), scenario)

    def test_rejects_inconsistent_frame_and_scenario_counts(self):
        cases = [
            ("missed-turn", dict(off_route=0, tracking=100), "off-route"),
            ("offline", dict(off_route=0, tracking=100), "off-route"),
            ("gps-loss", dict(off_route=0, tracking=99), "off-route"),
            ("rejoin", dict(off_route=0, tracking=100), "off-route"),
            ("wrong-way", dict(wrong_way=0, tracking=100), "wrong-way"),
            ("rejoin", dict(tracking=100), "frame count"),
            ("parking", dict(join=2), "join count"),
            ("rejoin", dict(join=1), "unexpected join"),
            ("rejoin", dict(unavailable=True), "availability"),
            ("offline", dict(unavailable=False), "availability"),
        ]
        for scenario, changes, message in cases:
            with self.subTest(scenario=scenario, changes=changes), self.assertRaisesRegex(
                    nav.ValidationError, message):
                nav.validate(json.dumps({**summary(scenario), **changes}), scenario)

    def test_single_argument_and_timeout(self):
        with patch.object(nav.subprocess, "run") as run:
            run.return_value = subprocess.CompletedProcess([], 0, json.dumps(summary("parking")).encode())
            nav.run_probe("parking")
            run.assert_called_once_with([str(nav.PROBE), "parking"], stdout=subprocess.PIPE,
                                        stderr=subprocess.DEVNULL, timeout=nav.TIMEOUT, check=False)
        with patch.object(nav.subprocess, "run", side_effect=subprocess.TimeoutExpired(
                "private", nav.TIMEOUT, output=b"private")):
            with self.assertRaisesRegex(nav.ValidationError, "^probe timed out$"):
                nav.run_probe("parking")

    def test_failure_never_prints_probe_output(self):
        for process in (subprocess.CompletedProcess([], 1, b"private"),
                        subprocess.CompletedProcess([], 0, b"private")):
            out, err = io.StringIO(), io.StringIO()
            with patch.object(nav.subprocess, "run", return_value=process), \
                    redirect_stdout(out), redirect_stderr(err):
                self.assertEqual(nav.main(["--scenario", "parking"]), 1)
            self.assertEqual(out.getvalue(), "")
            self.assertNotIn("private", err.getvalue())
            self.assertIn("parking failed", err.getvalue())

    def test_optional_scenario_runs_only_once(self):
        with patch.object(nav, "run_probe", return_value=summary("offline")) as run, redirect_stdout(io.StringIO()):
            self.assertEqual(nav.main(["--scenario", "offline"]), 0)
            run.assert_called_once_with("offline")


if __name__ == "__main__":
    unittest.main()
