"""Exercise the app-side synthetic Network session with an independent dashboard peer."""
import argparse
from contextlib import ExitStack
import json
import random
from pathlib import Path
import selectors
import socket
import subprocess
import sys

def available_ports():
    # Keep test listeners out of macOS's ephemeral outbound port range. Check
    # all four binds together and never mask a failed Network.framework bind.
    with ExitStack() as stack:
        ports = []
        for port in random.sample(range(20000, 40000), 64):
            listener = stack.enter_context(socket.socket())
            try:
                listener.bind(("127.0.0.1", port))
            except OSError:
                continue
            ports.append(port)
            if len(ports) == 4:
                return ports
    raise RuntimeError("could not allocate local test ports")


ROOT = Path(__file__).resolve().parents[1]
BINARY = ROOT / "build/SwiftPM/debug/EasyConnectProbe"
INSPECTOR = ROOT / "build/SwiftPM/debug/VideoInspector"


def exchange(fault="none", chunk_size=3, batch=False, bike=False, nk_route=None, minutes=0):
    ports = [str(port) for port in available_ports()]
    positive = fault in {"none", "delayed-wake"}
    command = [sys.executable, "Tools/DashSimulator/dash_simulator.py", "--ports", *ports,
               "--fault", fault, "--chunk-size", str(chunk_size)]
    if positive:
        command += ["--video", "--inspector", str(INSPECTOR)]
    if batch:
        command.append("--batch-pulls")
    profile = ["--dashboard"] if bike else []
    command += profile
    if nk_route == "split":
        profile.append("--display-fixture")
    if nk_route:
        command += ["--nk-route", nk_route]
    if minutes:
        if not bike or nk_route != "split" or minutes not in (1, 30):
            raise ValueError("endurance requires a split dashboard fixture")
        command += ["--minutes", str(minutes)]
        profile += ["--minutes", str(minutes)]
    # Progress must not accumulate in the unread result pipe during a long run.
    with subprocess.Popen(command, cwd=ROOT, stdout=subprocess.PIPE,
                          stderr=None if minutes else subprocess.STDOUT, text=True) as dashboard:
        try:
            with selectors.DefaultSelector() as selector:
                selector.register(dashboard.stdout, selectors.EVENT_READ)
                if not selector.select(timeout=10):
                    raise RuntimeError("simulator did not start")
            if json.loads(dashboard.stdout.readline()).get("event") != "listening":
                raise RuntimeError("simulator did not listen")
            phone = subprocess.run([str(BINARY), *profile, *ports], capture_output=True, text=True, timeout=40 + minutes * 60)
            output, _ = dashboard.communicate(timeout=10)
            if phone.returncode != (0 if positive else 1) or dashboard.returncode != 0:
                raise RuntimeError(f"session case failed: {fault}\n{phone.stdout}{phone.stderr}{output}")
            sender, peer = json.loads(phone.stdout), json.loads(output)
            expected = {"reject-wake": "wakeRejected", "disconnect": "connectionLost", "stalled-wake": "deadline"}
            mode = "dashboard-loopback" if bike else "synthetic-no-crypto"
            if sender.get("mode") != mode or peer.get("mode") != mode or sender.get("reason") != (
                    "completed" if positive else expected.get(fault, "protocolViolation")):
                raise RuntimeError("unexpected session disposition")
            if fault == "stalled-wake" and (sender.get("timeout_stage") != "Sent, awaiting reply"
                                             or "wake_ms" in sender or "first_frame_ms" in sender):
                raise RuntimeError("stalled wake timing misreported")
            if positive:
                if not 0 <= sender["wake_ms"] <= sender["first_frame_ms"] <= sender["elapsed_ms"]:
                    raise RuntimeError("connection timings out of order")
                count = 24 if bike else 12
                if minutes:
                    count = peer["decoded_frames"]
                    span = sender["last_frame_ms"] - sender["first_frame_ms"]
                    if span < minutes * 60_000 - 3000 or count < minutes * 60 or sender["elapsed_ms"] - sender["first_frame_ms"] < minutes * 60_000 - 100:
                        raise RuntimeError("short synthetic projection")
                    print(f"Loopback video span {span} ms, {count} decoded frames, {sender['media_starts']} starts, "
                          f"{sender['sent_video_bytes']} video bytes, {peer['max_gap_ms']} ms longest receive gap")
                if sender["media_starts"] != (peer["media_starts"] if minutes else (3 if nk_route else 2)):
                    raise RuntimeError("missing start or restart acknowledgement")
                if sender["sent_frames"] != count or sender["sent_video_bytes"] <= 0:
                    raise RuntimeError("completed video writes do not match decoded frames")
                if nk_route and peer.get("channels") != (3 if nk_route == "control" else 4):
                    raise RuntimeError("incorrect 450NK media route")
                if sender.get("frames") != count or sender.get("keyframes", 0) < 2 or peer.get("decoded_frames") != count or \
                        peer.get("pull_only") is not True or peer.get("result") != "PASS":
                    raise RuntimeError("missing independent decode/pull evidence")
            elif peer.get("result") != "fault-delivered":
                raise RuntimeError("missing injected fault evidence")
            print(f"PASS: {mode} session fault={fault}, chunk_size={chunk_size}, batched={batch}, route={nk_route}", flush=True)
        finally:
            if dashboard.poll() is None:
                dashboard.terminate()
                try:
                    dashboard.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    dashboard.kill(); dashboard.wait()


def local_termination():
    ports = [str(port) for port in available_ports()]
    result = subprocess.run([str(BINARY), "--stop-after", "0.3", *ports], capture_output=True, text=True, timeout=5)
    if result.returncode != 1 or json.loads(result.stdout).get("reason") != "stopped":
        raise RuntimeError("user Stop did not terminate pending wake")
    with socket.socket() as occupied:
        occupied.bind(("127.0.0.1", int(ports[1])))
        occupied.listen(1)
        result = subprocess.run([str(BINARY), *ports], capture_output=True, text=True, timeout=5)
        if result.returncode != 1 or json.loads(result.stdout).get("reason") != "listenerFailed":
            raise RuntimeError("occupied callback port did not terminate before wake")
    print("PASS: explicit Stop/pending wake and occupied callback port", flush=True)


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__, allow_abbrev=False)
    parser.add_argument("--minutes", choices=(1, 30), type=int,
                        help="run only the Mac split-channel endurance fixture for this duration")
    args = parser.parse_args(argv)
    if args.minutes is not None:
        exchange(bike=True, chunk_size=65536, nk_route="split", minutes=args.minutes)
        return
    for chunk in [1, 65536]:
        for batch in [False, True]:
            exchange(chunk_size=chunk, batch=batch)
    exchange(bike=True, batch=True)
    exchange(bike=True, chunk_size=65536)
    exchange(bike=True, chunk_size=65536, batch=True, nk_route="control")
    exchange(bike=True, chunk_size=1, nk_route="split")
    exchange("delayed-wake")
    for fault in ["reject-wake", "bad-xor", "oversized-pxc", "truncated-pxc", "unknown-command",
                  "duplicate-channel", "duplicate-media", "missing-channel", "early-start", "early-pull", "disconnect", "stalled-wake"]:
        exchange(fault)
    local_termination()
    print("PASS: loopback TCP and video. No physical dashboard was tested by this run.")


if __name__ == "__main__":
    main()
