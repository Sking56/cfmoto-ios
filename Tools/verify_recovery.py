"""Loopback recovery scenarios and Swift XCTest entry point."""
import argparse
from contextlib import closing
import json
from pathlib import Path
import select
import socket
import subprocess
import sys
import time

from DashSimulator.dash_simulator import PeerError, run
from verify_easyconnect import available_ports

ROOT = Path(__file__).resolve().parents[1]
SCENARIOS = ("resume", "twice", "disabled", "stop", "early", "stall")


def verify_scenario(scenario, inspector):
    if scenario not in SCENARIOS:
        raise ValueError("unknown scenario")
    inspector = Path(inspector)
    if not inspector.is_absolute() or not inspector.is_file():
        raise ValueError("inspector must be an absolute executable path")
    ports = available_ports()
    with closing(socket.socket()) as listener:
        listener.bind(("127.0.0.1", ports[0]))
        listener.listen(4)
        print(json.dumps({"event": "listening", "ports": ports}), flush=True)
        attempts = 2 if scenario in ("resume", "twice", "stall") else 1
        decoded = 0
        for attempt in range(1, attempts + 1):
            decoded += run("127.0.0.1", "127.0.0.1", ports, dashboard=True,
                           video=True, inspector=str(inspector), nk_route="split",
                           recovery=scenario, attempt=attempt, listener=listener)
        if select.select([listener], [], [], 1.3)[0]:
            raise PeerError("unexpected additional wake")
    return {"result": "PASS", "attempts": attempts, "decoded_frames": decoded}


def run_tests():
    build = ["swift", "build", "--scratch-path", "build/SwiftPM", "--product", "VideoInspector"]
    subprocess.run(build, cwd=ROOT, check=True, timeout=600)
    import os
    env = dict(os.environ, RECOVERY_PYTHON=sys.executable)
    command = ["swift", "test", "--scratch-path", "build/SwiftPM", "--filter", "RecoveryLoopbackTests"]
    result = subprocess.run(command, cwd=ROOT, env=env, stdout=subprocess.PIPE,
                            stderr=subprocess.STDOUT, text=True, timeout=300)
    print(result.stdout, end="")
    if result.returncode or any(
        f"PASS: recovery loopback scenario={name}" not in result.stdout for name in SCENARIOS
    ):
        raise RuntimeError("Swift recovery tests failed or did not execute every scenario")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scenario", choices=SCENARIOS)
    parser.add_argument("--inspector")
    args = parser.parse_args()
    if bool(args.scenario) != bool(args.inspector):
        parser.error("--scenario and --inspector must be supplied together")
    try:
        if args.scenario:
            print(json.dumps(verify_scenario(args.scenario, args.inspector)), flush=True)
        else:
            run_tests()
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        print(f"Recovery verification failed: {error}", file=sys.stderr, flush=True)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
