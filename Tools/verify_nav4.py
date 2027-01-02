"""Exercise the native dashboard path locally. No LAN, credentials or recording.

Use --scenario coverage [--seconds 16..22] with the existing Nav7 sample PBF.
The probe removes the map at 6 s and restores it at 12 s. The report includes
sender transition counters and decoded detailed/total frame counts for each
phase, excluding transition margins. Detail requires lateral contrast on both
sides of the route. Delivery gaps and frame counts check stream continuity.
Use --scenario multistop [--seconds 18..22] for two automatic arrivals
and a final free-map phase on one connection. Sender markers identify tracking
on each leg and both arrivals; decoded counts exclude transition margins.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor
import json
from pathlib import Path
import select
import socket
import subprocess
import sys
import time

from DashSimulator import dash_simulator as dash
from verify_easyconnect import available_ports

BIN = Path(__file__).resolve().parents[1] / ".build/debug"
LOOPBACK = "127.0.0.1"
CASES = {"live": 10, "day": 10, "gps": 22, "disconnect": 6, "stall": 16, "retry": 10}
OPTIONAL_CASES = {"reroute": 14, "streets": 14, "stationary": 7, "vector": 14, "coverage": 20, "freedrive": 20, "multistop": 20}


def require(ok, message):
    if not ok:
        raise dash.PeerError(message)


class Evidence:
    """Keep only the last distinct thumbnail. Compare navigation content, excluding the footer."""

    def __init__(self, scenario):
        self.scenario = scenario
        self.anchor = None
        self.street_frames = 0
        self.lateral = []
        self.frames = self.changes = self.flat = self.longest = 0
        self.keyframes = self.tracking = self.warning = self.recovered = 0
        self.started = time.monotonic()
        self.next_report = 60

    def image(self, image):
        require((image.get("width"), image.get("height")) == (800, 400), "wrong dimensions")
        require(image.get("nav4Marker") is False, "unexpected diagnostic strip")
        grid = image.get("nav4")
        require(isinstance(grid, list) and len(grid) == 512 and
                all(type(x) is int and 0 <= x <= 255 for x in grid), "missing image measurements")
        # Sample below the warning text. Its last line overlaps row 9.
        center = [grid[10*32+x] for x in (15, 16)]
        edge = [grid[y*32+3] for y in (9, 10)]
        light = self.scenario == "day"
        background = sum(edge) / len(edge)
        if self.scenario in ("vector", "coverage"):
            # A highlighted major road may occupy both original edge samples.
            # Estimate the map background from the median across both sides.
            sides = sorted(grid[y*32+x] for y in range(6, 12)
                           for x in (*range(1, 10), *range(22, 31)))
            background = sides[len(sides) // 2]
        require(background > 150 if light else background < 100, "unexpected color theme")
        # Daylight has a dark outline on white. Night has a bright arrow on charcoal.
        visible = all(background - v >= 10 if light else v - background >= 35 for v in center)
        if visible:
            self.tracking += 1
            if self.warning:
                self.recovered += 1
        elif (self.tracking and self.scenario == "gps" and
              all(grid[y*32+5] - background > 45 for y in (5, 6, 7))):
            # The warning glyph must appear where the route canvas previously was.
            require(not self.recovered, "warning returned after recovery")
            self.warning += 1
        if self.scenario in ("streets", "live", "stationary", "vector", "coverage"):
            # Sample the lateral map area away from the route, compass, scale and footer.
            sides = [sum(grid[y*32+x] >= 44 for y in range(6, 12) for x in xs)
                     for xs in (range(1, 10), range(22, 31))]
            detailed = min(sides) >= 8
            if detailed:
                self.street_frames += 1
            if self.scenario == "coverage":
                self.lateral.append(detailed)
        self.frames += 1
        patch = grid[:32*13]
        # Compare to the last substantial change so tiny codec fluctuations are ignored.
        if self.anchor is None:
            self.anchor = patch
        elif sum(abs(a-b) >= 10 for a, b in zip(patch, self.anchor)) >= 3:
            self.changes += 1
            self.anchor = patch
            self.flat = 0
        else:
            self.flat += 1
            self.longest = max(self.longest, self.flat)
        require(self.flat <= (150 if self.scenario in ("gps", "stationary") else 50), "decoded guidance froze")

    def coverage_phases(self, removed, restored):
        # Sender counters are sampled once per second. Exclude 1.5 s around
        # transitions to allow for sampling and encoder latency.
        require(type(removed) is int and type(restored) is int and
                15 < removed < restored < len(self.lateral), "invalid coverage boundaries")
        windows = (self.lateral[10:removed-15],
                   self.lateral[removed+15:restored-15],
                   self.lateral[restored+15:-5])
        require(all(len(window) >= 15 for window in windows), "short coverage phase")
        return [(sum(window), len(window)) for window in windows]

    def free_drive_phases(self, before, first, manual, guidance, after):
        # Sender counters are sampled each second. Leave a small margin for
        # transition and encoder latency when counting decoded frames.
        require(all(type(x) is int for x in (before, first, manual, guidance, after)) and
                0 < before < first < manual < guidance < after < self.frames, "invalid free-drive boundaries")
        counts = (before - 2, first - before - 4, manual - first - 4, guidance - manual - 4, self.frames - after - 2)
        require(min(counts) >= 5, "short free-drive phase")
        return counts

    def multistop_phases(self, sender):
        # Counters are sampled once per second; exclude transition margins.
        markers = [sender.get(key) for key in
                   ("leg1_sent", "first_arrival_sent", "leg2_sent",
                    "second_arrival_sent", "final_map_sent")]
        require(all(type(x) is int for x in markers) and
                0 < markers[0] < markers[1] < markers[2] < markers[3] < markers[4] < self.frames,
                "invalid multistop boundaries")
        counts = (markers[1] - markers[0] - 4, markers[3] - markers[2] - 4,
                  self.frames - markers[4] - 2)
        require(min(counts) >= 5, "short multistop phase")
        return counts

    def batch(self, packets):
        result = subprocess.run([str(BIN / "VideoInspector"), "--nav4"], input=b"".join(packets),
                                capture_output=True, timeout=10)
        require(result.returncode == 0, "decoder rejected video")
        summary = json.loads(result.stdout)
        require(summary.get("result") == "PASS" and summary.get("profile") == 66 and
                summary.get("level") == 31 and summary.get("keyframes", 0) >= 1, "bad H.264 profile or restart")
        images = summary.get("images", [])
        require(len(images) == len(packets) > 0, "incomplete decode")
        self.keyframes += summary["keyframes"]
        for image in images:
            self.image(image)
        elapsed = time.monotonic() - self.started
        if elapsed >= self.next_report:
            print(json.dumps(dict(event="progress", seconds=int(elapsed), decoded=self.frames,
                                  changes=self.changes, longest_static_frames=self.longest)), flush=True)
            self.next_report += 60

    def validate(self, metrics, sender, seconds):
        require(self.frames == metrics["video_frames"] and self.frames >= 10, "frame count mismatch")
        require(sender.get("result") == "PASS" and sender["sent"] >= self.frames, "sender rejected run")
        require(self.tracking >= self.frames * (0.6 if self.scenario in ("gps", "reroute") else 0.85),
                "vehicle marker missing")
        require(sender.get("reason") == "connectionLost", "unexpected session end")
        require(self.keyframes >= metrics["media_starts"], "restart missing decoded keyframe")
        if self.scenario in ("disconnect", "stall"):
            require(self.frames == 12, "unexpected fault frame count")
        require(metrics["max_gap_ms"] < 5000, "video delivery gap")
        if self.scenario == "reroute":
            require(sender.get("reroute_rejected") is True and sender.get("reroute_accepted") is True and
                    sender.get("reroute_resumed") is True and sender.get("attempts") == 1,
                    "replacement or continuity missing")
            require(sender.get("sent_at_resume", 0) > sender.get("sent_at_deviation", 0) > 0,
                    "stream did not advance after replacement")
            require(self.frames >= seconds * 6 and metrics["elapsed_seconds"] >= seconds - 0.5 and
                    self.changes >= seconds // 3, "short or static reroute run")
        if self.scenario == "multistop":
            self.multistop_phases(sender)
            require(sender.get("attempts") == 1 and sender.get("arrivals") == 2 and
                    self.frames >= seconds * 6 and metrics["elapsed_seconds"] >= seconds - 0.5 and
                    self.changes >= seconds // 3, "multistop arrivals or continuity missing")
        if self.scenario == "freedrive":
            self.free_drive_phases(sender.get("map_before_sent"), sender.get("first_guidance_sent"),
                                   sender.get("manual_map_sent"), sender.get("guidance_sent"),
                                   sender.get("map_after_sent"))
            require(sender.get("attempts") == 1 and sender.get("arrived") is True and
                    self.frames >= seconds * 6 and metrics["elapsed_seconds"] >= seconds - 0.5 and
                    self.changes >= seconds // 3, "free-drive transition or continuity missing")
        if self.scenario == "coverage":
            phases = self.coverage_phases(sender.get("map_removed_at_sent"), sender.get("map_restored_at_sent"))
            require(phases[0][0] >= phases[0][1] * 0.65 and
                    phases[1][0] <= phases[1][1] * 0.20 and
                    phases[2][0] >= phases[2][1] * 0.65,
                    "decoded lateral detail did not disappear and return")
            require(sender.get("attempts") == 1 and self.frames >= seconds * 6 and
                    metrics["elapsed_seconds"] >= seconds - 0.5 and sender.get("advanced") is True,
                    "coverage stream interrupted or stalled")
            require(self.changes >= seconds // 3, "coverage route froze")
        if self.scenario == "stationary":
            require(self.frames >= seconds * 6 and metrics["elapsed_seconds"] >= seconds - 0.5,
                    "stationary stream stalled")
            require(0 < sender["rendered"] <= 4, "unchanged frames redrawn")
            metrics["rendered"] = sender["rendered"]
        if self.scenario in ("streets", "stationary", "vector"):
            require(self.street_frames >= self.frames * 0.65, "street layer missing")
        if self.scenario in ("live", "day", "gps", "streets", "vector"):
            require(sender.get("advanced") is True and self.changes >= seconds // 3, "no route progress")
            require(self.frames >= seconds * 6 and metrics["elapsed_seconds"] >= seconds - 0.5,
                    "short or slow run")
        if self.scenario == "gps":
            require(sender.get("gps_recovered") is True and self.warning >= 15 and self.recovered >= 15 and 75 <= self.longest <= 120,
                    "missing decoded GPS warning or recovery")


def session(listener, ports, scenario, seconds):
    evidence = Evidence(scenario)

    def pull(stream, control, ctrl, data):
        # Decode off the pull clock, with at most one batch in flight.
        with ThreadPoolExecutor(max_workers=1) as pool:
            pending = None

            def submit(packets):
                nonlocal pending
                if pending is not None:
                    pending.result()
                pending = pool.submit(evidence.batch, packets)

            metrics = dash.nav4_pulls(stream, control, ctrl, data, seconds,
                                      "live" if scenario in ("reroute", "streets", "stationary", "vector", "coverage", "freedrive", "multistop") else scenario, submit)
            if pending is not None:
                pending.result()
            return metrics

    metrics = dash.run(LOOPBACK, LOOPBACK, ports, dashboard=True, video=True, nk_route="split",
                       listener=listener, nav4=pull)
    return evidence, metrics


def exercise(scenario, seconds):
    ports = available_ports()
    with socket.socket() as listener:
        listener.bind((LOOPBACK, ports[0]))
        listener.listen(1)
        command = [str(BIN / "Nav4Probe"), scenario, str(seconds), *map(str, ports)]
        process = subprocess.Popen(command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        try:
            if scenario == "retry":
                first, first_metrics = session(listener, ports, "disconnect", seconds)
                evidence, metrics = session(listener, ports, "live", seconds)
            else:
                evidence, metrics = session(listener, ports, scenario, seconds)
                if scenario in ("reroute", "coverage", "freedrive", "multistop"):
                    require(not select.select([listener], [], [], 0)[0], "unexpected reconnect")
            output, _ = process.communicate(timeout=12)
            require(process.returncode == 0, "probe rejected session end")
            sender = json.loads(output)
            if scenario == "retry":
                require(sender.get("attempts") == 2 and not select.select([listener], [], [], 0)[0],
                        "unexpected retry count")
                first.validate(first_metrics, {**sender, "sent": sender["first_sent"]}, seconds)
                metrics.update(attempts=2, first_decoded=first.frames)
        finally:
            if process.poll() is None:
                process.kill()
            process.wait()
            process.stdout.close()
    evidence.validate(metrics, sender, seconds)
    # On timed runs we deliberately close the peer. Report that separately
    # from an unexpected disconnect or a sender-side watchdog expiry.
    end = {"stall": "pull_watchdog", "disconnect": "peer_disconnect"}.get(scenario, "receiver_finished")
    if scenario in ("streets", "live", "stationary", "vector"):
        metrics["street_frames"] = evidence.street_frames
    if scenario == "multistop":
        metrics["multistop_decoded_phases"] = evidence.multistop_phases(sender)
        metrics["attempts"] = sender["attempts"]
        metrics["arrivals"] = sender["arrivals"]
    if scenario == "freedrive":
        metrics["free_drive_phases"] = evidence.free_drive_phases(
            sender["map_before_sent"], sender["first_guidance_sent"], sender["manual_map_sent"],
            sender["guidance_sent"], sender["map_after_sent"])
        metrics["attempts"] = sender["attempts"]
    if scenario == "coverage":
        phases = evidence.coverage_phases(sender["map_removed_at_sent"], sender["map_restored_at_sent"])
        metrics["coverage_detail_phases"] = [
            dict(detailed=detail, decoded=count) for detail, count in phases]
        metrics["map_removed_at_sent"] = sender["map_removed_at_sent"]
        metrics["map_restored_at_sent"] = sender["map_restored_at_sent"]
    return dict(result="PASS", scenario=scenario, decoded=evidence.frames, changes=evidence.changes,
                longest_static_frames=evidence.longest, keyframes=evidence.keyframes,
                warning_frames=evidence.warning, recovered_frames=evidence.recovered,
                end=end, **metrics)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--scenario", choices={**CASES, **OPTIONAL_CASES})
    parser.add_argument("--seconds", type=int)
    args = parser.parse_args()
    if args.seconds is not None:
        valid = (args.scenario in ("live", "day") and 6 <= args.seconds <= 1800 or
                 args.scenario in ("reroute", "streets") and 12 <= args.seconds <= 16 or
                 args.scenario in ("coverage", "freedrive") and 16 <= args.seconds <= 22 or
                 args.scenario == "multistop" and 18 <= args.seconds <= 22)
        if not valid:
            parser.error("--seconds requires live/day (6–1800) reroute/streets (12–16), coverage/freedrive (16–22), or multistop (18–22)")
    for scenario in ([args.scenario] if args.scenario else CASES):
        try:
            seconds = args.seconds or {**CASES, **OPTIONAL_CASES}[scenario]
            if scenario == "streets":
                baseline = exercise("live", seconds)
                require(baseline["street_frames"] < baseline["decoded"] * 0.1, "invalid route-only control")
            summary = exercise(scenario, seconds)
            if scenario == "streets":
                summary.update(control_decoded=baseline["decoded"], control_street_frames=baseline["street_frames"])
            print(json.dumps(summary), flush=True)
        except (ValueError, OSError, KeyError, TypeError, RuntimeError, subprocess.SubprocessError) as exc:
            print(f"NAV-4E {scenario} failed ({exc})", file=sys.stderr)
            return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
