"""Validate NAV-5 offline reroute probe summaries."""
import argparse
import json
from pathlib import Path
import subprocess
import sys

PROBE = Path(__file__).resolve().parents[1] / ".build/debug/Nav5Probe"
SCENARIOS = ("missed-turn", "wrong-way", "gps-loss", "offline", "parking", "rejoin")
COUNTS = ("frames", "requests", "replacements", "off_route", "wrong_way", "waiting", "join", "tracking")
FLAGS = ("unavailable", "restored", "final_tracking")
FIELDS = {"result", "scenario", *COUNTS, *FLAGS}
REPLACEMENTS = {"missed-turn", "wrong-way"}
TIMEOUT = 30


class ValidationError(Exception):
    """A failure message safe to display without probe output."""


def unique_object(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValidationError("duplicate JSON field")
        result[key] = value
    return result


def validate(raw, scenario):
    if scenario not in SCENARIOS:
        raise ValidationError("unknown scenario")
    try:
        summary = json.loads(raw, object_pairs_hook=unique_object)
    except (ValueError, UnicodeError, RecursionError):
        raise ValidationError("invalid JSON") from None
    if type(summary) is not dict or set(summary) != FIELDS:
        raise ValidationError("unexpected summary fields")
    if summary["result"] != "PASS" or summary["scenario"] != scenario:
        raise ValidationError("unexpected result or scenario")
    if any(type(summary[key]) is not int or summary[key] < 0 for key in COUNTS):
        raise ValidationError("invalid count")
    if any(type(summary[key]) is not bool for key in FLAGS):
        raise ValidationError("invalid flag")
    if summary["frames"] == 0 or summary["tracking"] == 0 or not summary["final_tracking"]:
        raise ValidationError("tracking did not finish")
    if summary["requests"] != (0 if scenario == "parking" else 1):
        raise ValidationError("unexpected request count")
    if summary["replacements"] != (1 if scenario in REPLACEMENTS else 0):
        raise ValidationError("unexpected replacement count")
    if scenario in REPLACEMENTS and not summary["restored"]:
        raise ValidationError("guidance was not restored")
    if sum(summary[key] for key in ("tracking", "waiting", "off_route", "wrong_way")) != summary["frames"]:
        raise ValidationError("frame count mismatch")
    if summary["join"] > summary["off_route"] + summary["wrong_way"]:
        raise ValidationError("join count exceeds deviation frames")
    if scenario != "parking" and summary["join"] != 0:
        raise ValidationError("unexpected join")
    if summary["unavailable"] != (scenario == "offline"):
        raise ValidationError("unexpected availability")
    if scenario in ("missed-turn", "offline", "gps-loss", "rejoin") and summary["off_route"] == 0:
        raise ValidationError("off-route evidence missing")
    if scenario == "wrong-way" and summary["wrong_way"] == 0:
        raise ValidationError("wrong-way evidence missing")
    if scenario == "gps-loss" and summary["waiting"] == 0:
        raise ValidationError("GPS waiting missing")
    if scenario == "parking" and summary["join"] == 0:
        raise ValidationError("parking join missing")
    return summary


def run_probe(scenario):
    if scenario not in SCENARIOS:
        raise ValidationError("unknown scenario")
    try:
        process = subprocess.run([str(PROBE), scenario], stdout=subprocess.PIPE,
                                 stderr=subprocess.DEVNULL, timeout=TIMEOUT, check=False)
    except subprocess.TimeoutExpired:
        raise ValidationError("probe timed out") from None
    except OSError:
        raise ValidationError("probe could not be started") from None
    if process.returncode != 0:
        raise ValidationError("probe failed")
    return validate(process.stdout, scenario)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scenario", choices=SCENARIOS)
    args = parser.parse_args(argv)
    for scenario in ((args.scenario,) if args.scenario else SCENARIOS):
        try:
            summary = run_probe(scenario)
        except ValidationError as error:
            print(f"NAV-5 {scenario} failed ({error})", file=sys.stderr)
            return 1
        print(json.dumps(summary, sort_keys=True), flush=True)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
