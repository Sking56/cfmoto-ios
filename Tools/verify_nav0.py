"""NAV-0 synthetic card receiver. Run without arguments for Mac loopback checks."""
import argparse
from contextlib import ExitStack
import ipaddress
import json
import os
from pathlib import Path
import secrets
import select
import socket
import struct
import subprocess
import sys
import time

from DashSimulator.dash_simulator import (
    PeerError, expect, expect_idle, json_body, media, pxc, read_pxc,
    read_video, require_startup_order,
)
from verify_easyconnect import available_ports
from nav0_advertisement import advertise

ROOT = Path(__file__).resolve().parents[1]
BIN = ROOT / "build/SwiftPM/debug"
PRIVATE = tuple(ipaddress.ip_network(n) for n in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"))


class StaleVideo(PeerError):
    pass


class Disconnected(PeerError):
    pass


class TransportSilence(PeerError):
    pass


class DecodeFailure(PeerError):
    pass


class Freshness:
    """Track decoded pixels, independent of the number of successful writes."""
    def __init__(self):
        self.last = None
        self.advance_at = None
        self.first_at = None
        self.decoded_at = None
        self.advances = self.repeats = self.frames = 0
        self.max_gap = 0.0
        self.repeat_since = None
        self.repeat_gap = 0.0

    def observe(self, counter, now):
        if type(counter) is not int or not 0 < counter <= 0xffffffff:
            raise DecodeFailure("invalid pixel counter")
        if self.last is not None and counter < self.last:
            raise StaleVideo("pixel counter regressed")
        previous_at = self.decoded_at
        self.frames += 1
        self.decoded_at = now
        if self.last is None:
            self.first_at = self.advance_at = now
        elif counter == self.last:
            self.repeats += 1
            if self.repeat_since is None:
                self.repeat_since = now
            self.repeat_gap = max(self.repeat_gap, now - previous_at)
        else:
            self.max_gap = max(self.max_gap, now - self.advance_at)
            self.advance_at = now
            self.advances += 1
            self.repeat_since = None
            self.repeat_gap = 0.0
        self.last = counter

    def gap(self, now):
        return 0 if self.advance_at is None else max(self.max_gap, now - self.advance_at)

    def fresh(self, now):
        if (self.advances < 10 or self.advance_at - self.first_at < 1
                or self.gap(now) > 5):
            raise StaleVideo("insufficient fresh decoded video")

    def span(self):
        return 0 if self.first_at is None else self.decoded_at - self.first_at

    def freeze(self, now):
        if (self.advances < 10 or self.repeats < 50
                or not 1 <= self.advance_at - self.first_at <= 4
                or self.repeat_since is None or self.decoded_at - self.repeat_since < 15
                or self.repeat_gap > 2 or not 0 <= now - self.decoded_at <= 2):
            raise StaleVideo("missing initial advances or sustained freeze")

    def summary(self, now):
        return {"decoded": self.frames, "advances": self.advances, "repeats": self.repeats,
                "longest_gap_ms": round(self.gap(now) * 1000), "decoded_span_ms": round(self.span() * 1000)}


def stop_process(process):
    if process.poll() is None:
        process.terminate()
        try:
            process.wait(timeout=3)
        except subprocess.TimeoutExpired:
            process.kill()
            process.wait(timeout=3)
    for pipe in (process.stdin, process.stdout):
        if pipe:
            pipe.close()


class Inspector:
    """One bounded input packet and one streamed JSON result per decoded image."""
    def __init__(self, executable, preview=False):
        command = [str(executable), "--nav-0"]
        if preview:
            command.append("--preview")
        self.process = subprocess.Popen(command, stdin=subprocess.PIPE,
                                        stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0)
        self.pending = bytearray()
        os.set_blocking(self.process.stdin.fileno(), False)
        os.set_blocking(self.process.stdout.fileno(), False)

    def decode(self, packet):
        deadline = time.monotonic() + 5
        view = memoryview(packet)
        while view or b"\n" not in self.pending:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise PeerError("inspector deadline")
            read, write, _ = select.select([self.process.stdout], [self.process.stdin] if view else [], [], remaining)
            if write:
                view = view[os.write(self.process.stdin.fileno(), view):]
            if read:
                chunk = os.read(self.process.stdout.fileno(), 4096)
                if not chunk or len(self.pending) + len(chunk) > 4096:
                    raise PeerError("invalid inspector output")
                self.pending.extend(chunk)
        line, _, rest = self.pending.partition(b"\n")
        self.pending = bytearray(rest)
        if rest:
            raise DecodeFailure("extra inspector output")
        result = json.loads(line)
        if set(result) != {"counter"}:
            raise PeerError("unexpected inspector result")
        return result["counter"]

    def close(self):
        # Give the preview a clean EOF so AppKit can release its window and buffers.
        if self.process.stdin and not self.process.stdin.closed:
            self.process.stdin.close()
        if self.process.poll() is None:
            try:
                self.process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                pass
        stop_process(self.process)

    def finish(self):
        self.process.stdin.close()
        try:
            code = self.process.wait(timeout=3)
        except subprocess.TimeoutExpired as error:
            raise DecodeFailure("inspector did not finish") from error
        if code:
            raise DecodeFailure("inspector failed at end of stream")


def private_address(value):
    address = ipaddress.ip_address(value)
    if address.version != 4 or not any(address in network for network in PRIVATE):
        raise ValueError("bind must be a private IPv4 address")
    return address


def local_network(address):
    """Require an actual local interface and its subnet for LAN callbacks."""
    import re
    hardware = subprocess.run(["/usr/sbin/networksetup", "-listallhardwareports"], capture_output=True,
                              text=True, check=True, timeout=5).stdout
    wifi = re.search(r"Hardware Port: (?:Wi-Fi|AirPort)\s+Device: (\w+)", hardware)
    if not wifi:
        raise ValueError("Wi-Fi interface unavailable")
    output = subprocess.run(["/sbin/ifconfig", wifi[1]], capture_output=True, text=True, check=True, timeout=5).stdout
    for match in re.finditer(r"\binet\s+(\d+\.\d+\.\d+\.\d+)\s+netmask\s+(0x[0-9a-fA-F]+|[\d.]+)", output):
        if match[1] == str(address):
            mask = int(match[2], 16) if match[2].startswith("0x") else int(ipaddress.IPv4Address(match[2]))
            network = ipaddress.IPv4Network((address, str(ipaddress.IPv4Address(mask))), strict=False)
            return network
    raise ValueError("bind address is not assigned to a local interface")


def handshake(listener, ports, stack, network=None, local=None):
    wake, remote = listener.accept()
    stack.enter_context(wake)
    host = ipaddress.ip_address(remote[0])
    if (network is None and str(host) != "127.0.0.1") or (network is not None and
            (host not in network or not any(host in n for n in PRIVATE) or host == local
             or host == network.network_address or host == network.broadcast_address)):
        raise PeerError("untrusted wake source")
    wake.settimeout(4)
    command, body, reserved = read_pxc(wake)
    if command != 0x70000010 or reserved or json.loads(body) != {
        "phoneType": "Android", "packageName": "com.cfmoto.cfmotointernational"
    }:
        raise PeerError("invalid wake")
    wake.sendall(pxc(0x70000011, json_body({"status": True})))

    def callback(port):
        source = (str(local), 0) if local is not None else None
        connection = stack.enter_context(socket.create_connection((str(host), port), timeout=4, source_address=source))
        connection.settimeout(4)
        return connection

    ctrl = callback(ports[1])
    ctrl.sendall(pxc(0x10000) + pxc(0x70000000))
    expect(ctrl, "pxc", 0x10001)
    expect(ctrl, "pxc", 0x70000001)
    ctrl.sendall(pxc(0x10010, json_body({"HUID": "SYNTHETIC-HU-0001"})))
    identity = json.loads(expect(ctrl, "pxc", 0x10011, None))
    if not (isinstance(identity, dict) and identity.get("phoneBrand") == "Apple" and identity.get("phoneModel") == "iPhone"
            and identity.get("pubkey") and identity.get("encryptedHUID")
            and identity.get("supportH264IFrame") is True):
        raise PeerError("invalid dashboard identity")
    ctrl.sendall(pxc(0x10690, bytes([0, 255, 2])))
    expect(ctrl, "pxc", 0x10691)
    data = callback(ports[1])
    data.sendall(pxc(0x20000))
    expect(data, "pxc", 0x20001)
    for channel, command in ((ctrl, 0x10470), (ctrl, 0x10450), (ctrl, 0x103b0), (data, 0x104a0)):
        channel.sendall(pxc(command))
        expect(channel, "pxc", command + 1)
    control = callback(ports[2])
    capture = bytearray(204)
    struct.pack_into("<HHiii", capture, 0, 800, 400, 0, 2, 2)
    control.sendall(media(16, capture) + media(112) * 2)
    expect(control, "media", 17, struct.pack("<iHHB", 2, 800, 400, 0))
    expect(control, "media", 113)
    expect(control, "media", 113)
    expect_idle(control)
    stream = callback(ports[3])
    return stream, ctrl, data


class LockGate:
    """Keep receiving while waiting for a human boundary; never certify a lock."""
    def __init__(self, fd):
        self.fd = fd
        self.ready_at = None
        self.confirmed = False
        self.line = bytearray()

    def ready(self, now):
        self.ready_at = now
        print(json.dumps({"event": "awaiting_lock", "locked_certified": False}), flush=True)
        print("Lock the iPhone manually, then press Return here within 90 seconds.", file=sys.stderr, flush=True)

    def poll(self, now):
        if self.ready_at is None or self.confirmed:
            return
        if now - self.ready_at >= 90:
            raise PeerError("lock confirmation timed out")
        if select.select([self.fd], [], [], 0)[0]:
            data = os.read(self.fd, 4096)
            if not data or len(self.line) + len(data) > 4096:
                raise PeerError("invalid lock confirmation input")
            self.line.extend(data)
            self.confirmed = b"\n" in self.line


def receive(listener, ports, inspector_path, mode, seconds, network=None, local=None, probe=None, gate=None, preview=False):
    if preview and mode != "lan" and not (mode == "live" and probe is not None):
        raise ValueError("preview requires LAN mode")
    with ExitStack() as stack:
        try:
            stream, ctrl, data = handshake(listener, ports, stack, network, local)
        except OSError as error:
            raise Disconnected("handshake connection failed") from error
        started = time.monotonic()
        try:
            inspector = Inspector(inspector_path, preview=preview)
        except OSError as error:
            raise DecodeFailure("inspector could not start") from error
        stack.callback(inspector.close)
        freshness = Freshness()
        measurement = None
        next_pull = started
        next_report = started + 30
        first = True
        while True:
            if gate is None and time.monotonic() - started >= seconds:
                break
            if gate is not None:
                gate.poll(time.monotonic())
                if gate.ready_at is None and time.monotonic() - started > 15:
                    raise StaleVideo("initial video did not become fresh")
                if measurement is not None and measurement.span() >= seconds:
                    break
            if probe is not None and probe.poll() is not None:
                raise Disconnected("sender exited before receiver closure")
            time.sleep(max(0, next_pull - time.monotonic()))
            try:
                for channel in select.select([ctrl, data], [], [], 0)[0]:
                    expect(channel, "pxc", 0x70000000)
                    channel.sendall(pxc(0x70000001))
                stream.sendall(media(114))
                packet, types = read_video(stream)
            except socket.timeout as error:
                raise TransportSilence("video response timed out") from error
            except (OSError, PeerError) as error:
                if isinstance(error, OSError) or str(error) == "unexpected EOF":
                    raise Disconnected("peer closed during observation") from error
                raise DecodeFailure("invalid video packet") from error
            try:
                counter = inspector.decode(packet)
            except (OSError, ValueError) as error:
                raise DecodeFailure("independent decode failed") from error
            now = time.monotonic()
            if first:
                if now - started > 5:
                    raise DecodeFailure("first decoded frame exceeded deadline")
                try:
                    require_startup_order(types)
                except PeerError as error:
                    raise DecodeFailure("invalid startup video") from error
                first = False
            freshness.observe(counter, now)
            if mode != "freeze" and freshness.gap(now) > 5:
                raise StaleVideo("decoded counter stopped advancing")
            if gate is not None:
                if gate.ready_at is None:
                    try:
                        freshness.fresh(now)
                    except StaleVideo:
                        pass
                    else:
                        gate.ready(now)
                elif gate.confirmed:
                    if measurement is None:
                        measurement = Freshness()
                        print(json.dumps({"event": "measurement_started", "locked_certified": False}), flush=True)
                    measurement.observe(counter, now)
            if mode == "lan" and now >= next_report:
                current = measurement or freshness
                print(json.dumps({"event": "progress", "elapsed_seconds": round(now - current.first_at),
                                  **current.summary(now)}), flush=True)
                next_report = now + 30
            next_pull = max(next_pull + 0.1, now)
            if mode == "disconnect":
                if now - started > seconds:
                    raise StaleVideo("disconnect freshness deadline exceeded")
                if freshness.advances >= 10 and freshness.advance_at - freshness.first_at >= 1:
                    break
        now = time.monotonic()
        if mode == "freeze":
            freshness.freeze(now)
        else:
            freshness.fresh(now)
            if now - freshness.advance_at > 2:
                raise StaleVideo("no recent decoded advance")
            if gate is not None:
                if measurement is None or measurement.span() < seconds:
                    raise StaleVideo("locked observation span too short")
                measurement.fresh(now)
            elif mode != "disconnect" and freshness.span() < seconds - 3:
                raise StaleVideo("decoded span too short")
        inspector.finish()
        if probe is not None and probe.poll() is not None:
            raise Disconnected("sender exited before receiver closure")
        if mode == "disconnect":
            # Abort the media socket to inject a distinct peer failure after fresh video.
            stream.setsockopt(socket.SOL_SOCKET, socket.SO_LINGER, struct.pack("ii", 1, 0))
            stream.close()
            if probe is None:
                raise PeerError("disconnect requires an owned sender")
            try:
                probe.wait(timeout=10)
            except subprocess.TimeoutExpired as error:
                raise Disconnected("sender did not terminate on media reset") from error
            if probe.returncode:
                raise Disconnected("sender failed after media reset")
        return (measurement or freshness).summary(now)


def mac_case(mode, inspector, probe, *, preview=False, probe_args=()):
    ports = available_ports()
    with ExitStack() as stack:
        listener = stack.enter_context(socket.socket())
        listener.bind(("127.0.0.1", ports[0]))
        listener.listen(1)
        listener.settimeout(12)
        process = subprocess.Popen([str(probe), mode, *map(str, ports), *probe_args], stdout=subprocess.PIPE,
                                   stderr=subprocess.DEVNULL, text=True, start_new_session=True)
        stack.callback(stop_process, process)
        result = receive(listener, ports, inspector, mode, {"live": 6, "freeze": 18, "disconnect": 6}[mode],
                         probe=process, preview=preview)
        try:
            output, _ = process.communicate(timeout=10)
        except subprocess.TimeoutExpired as error:
            raise PeerError("probe did not stop after peer closure") from error
        summary = json.loads(output)
        if process.returncode or summary.get("reason") not in ("connectionLost", "sendFailed"):
            raise PeerError("unexpected probe termination")
        if type(summary.get("rendered")) is not int or type(summary.get("sent")) is not int:
            raise PeerError("invalid probe counters")
        if summary["rendered"] < 10 or summary["sent"] < result["decoded"]:
            raise PeerError("insufficient probe counters")
        if mode == "freeze" and summary["rendered"] > 40:
            raise PeerError("freeze renderer continued")
        return {"scenario": mode, **result}


def main(directory=None, description=None, require_lan=False):
    directory = directory or BIN
    parser = argparse.ArgumentParser(description=description or __doc__)
    parser.add_argument("--bind", help="opt in to a trusted private Mac IPv4 LAN receiver")
    parser.add_argument("--seconds", type=int)
    parser.add_argument("--after-lock", action="store_true", help="wait for manual lock confirmation on stdin")
    parser.add_argument("--preview", action="store_true", help="show live video in LAN mode")
    args = parser.parse_args()
    if require_lan and (not args.bind or args.seconds is None or not 5 <= args.seconds <= 240):
        parser.error("NAV-2E requires --bind and --seconds 5..240")
    if bool(args.bind) != (args.seconds is not None) or (args.seconds is not None and not 5 <= args.seconds <= 2220):
        parser.error("--bind and --seconds 5..2220 must be supplied together")
    if args.preview and not args.bind:
        parser.error("--preview requires --bind and --seconds")
    if args.after_lock and not args.bind:
        parser.error("--after-lock requires --bind and --seconds")
    try:
        inspector = directory / "VideoInspector"
        if args.bind:
            address = private_address(args.bind)
            network = local_network(address)
            with ExitStack() as stack:
                listener = stack.enter_context(socket.socket())
                listener.bind((str(address), 10930))
                listener.listen(1)
                listener.settimeout(60)
                code = secrets.token_hex(3).upper()
                advertiser = stack.enter_context(advertise(str(address), code))
                print(json.dumps({"event": "listening", "code": code}), flush=True)
                result = receive(listener, [10930, 10922, 10921, 10920], inspector, "lan", args.seconds,
                                 network, address, gate=LockGate(sys.stdin.fileno()) if args.after_lock else None,
                                 preview=args.preview)
                if advertiser.poll() is not None:
                    raise PeerError("service advertisement stopped")
                print(json.dumps({"result": "OBSERVED", "locked_certified": False, **result}))
        else:
            for mode in ("live", "freeze", "disconnect"):
                print(json.dumps(mac_case(mode, inspector, directory / "Nav0Probe")), flush=True)
            print("PASS: NAV-0 loopback checks", flush=True)
    except (OSError, ValueError, RuntimeError, subprocess.SubprocessError) as error:
        # Avoid printing addresses, service names or peer-provided data.
        label = "NAV-2E" if require_lan else "NAV-0"
        print(f"{label} failed ({type(error).__name__})", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
