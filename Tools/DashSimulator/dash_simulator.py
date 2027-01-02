"""Independent synthetic EasyConnect dashboard peer. No firmware/crypto claim."""
import argparse
from contextlib import ExitStack
import json
import select
import socket
import struct
import subprocess
import sys
import time


class PeerError(ValueError):
    pass


def pxc(command, body=b"", reserved=0):
    total = 16 + len(body)
    if total > 1024 * 1024:
        raise PeerError("oversized PXC frame")
    return struct.pack("<IIII", command, total, command ^ total, reserved) + body


def media(command, body=b"", token=0):
    if len(body) > 65535:
        raise PeerError("oversized media frame")
    return struct.pack("<hHi", command, len(body), token) + body


def exact(connection, count):
    parts = bytearray()
    while len(parts) < count:
        data = connection.recv(min(count - len(parts), 65536))
        if not data:
            raise PeerError("unexpected EOF")
        parts.extend(data)
    return bytes(parts)


def read_pxc(connection):
    command, total, checksum, reserved = struct.unpack("<IIII", exact(connection, 16))
    if checksum != command ^ total:
        raise PeerError("invalid PXC XOR")
    if total < 16 or total > 1024 * 1024:
        raise PeerError("invalid PXC size")
    return command, exact(connection, total - 16), reserved


def read_media(connection):
    command, length, token = struct.unpack("<hHi", exact(connection, 8))
    return command, exact(connection, length), token


def json_body(value):
    return json.dumps(value, separators=(",", ":")).encode("utf-8")


def send_chunks(connection, data, chunk_size):
    for offset in range(0, len(data), chunk_size):
        connection.sendall(data[offset:offset + chunk_size])


def expect(connection, wire, command, body=b""):
    actual, payload, field = read_pxc(connection) if wire == "pxc" else read_media(connection)
    if actual != command or field != 0 or (body is not None and payload != body):
        raise PeerError("unexpected reply shape")
    return payload


def expect_closed(connection):
    try:
        data = connection.recv(1)
    except ConnectionResetError:
        return
    if data:
        raise PeerError("rejected session produced a reply")
    if data != b"":
        raise PeerError("session did not close")


def expect_idle(connection):
    if select.select([connection], [], [], 0.05)[0]:
        raise PeerError("unsolicited media or early close")


def read_video(connection):
    header = exact(connection, 4)
    length, = struct.unpack("<I", header)
    if not 0 < length <= 1024 * 1024:
        raise PeerError("invalid raw-video size")
    body = exact(connection, length)
    if not body.startswith(b"\x00\x00\x00\x01"):
        raise PeerError("missing Annex-B start code")
    nals = body.split(b"\x00\x00\x00\x01")[1:]
    if any(not nal or nal[0] & 0x80 for nal in nals):
        raise PeerError("invalid Annex-B unit")
    return header + body, [nal[0] & 31 for nal in nals]


def inspect_video(inspector, packets, height=384, min_keyframes=2):
    result = subprocess.run([inspector], input=b"".join(packets), capture_output=True, timeout=30)
    if result.returncode != 0:
        raise PeerError("independent video decode failed")
    summary = json.loads(result.stdout)
    images = summary.get("images", [])
    if summary.get("result") != "PASS" or len(images) != len(packets) or summary.get("profile") != 66 or summary.get("level") != 31:
        raise PeerError("unexpected decoded video profile/count")
    for index, image in enumerate(images):
        if image.get("width") != 800 or image.get("height") != height or abs(image.get("markerX", -1000) - (index % 44) * 16) > 8:
            raise PeerError("wrong decoded geometry or stale/static frame")
        colors = image.get("colors", [])
        expected = [[240, 20, 20], [20, 240, 20], [20, 20, 240]]
        if len(colors) != 3 or any(len(actual) != 3 or any(abs(a - b) > 45 for a, b in zip(actual, target))
                                   for actual, target in zip(colors, expected)):
            raise PeerError("wrong decoded calibration colors")
    if summary.get("keyframes", 0) < min_keyframes:
        raise PeerError("restart did not produce a fresh keyframe")
    return summary


def require_startup_order(types):
    if not all(value in types for value in [7, 8, 5]):
        raise PeerError("startup/restart lacks SPS/PPS/IDR")
    first_slice = next((index for index, value in enumerate(types) if value in [1, 5]), len(types))
    if not types.index(7) < types.index(8) < first_slice or types[first_slice] != 5:
        raise PeerError("startup/restart parameter sets must precede first IDR slice")


def verify_pulls(stream, start_socket, ctrl, data, inspector, batch_pulls, chunk_size, dashboard, extra, mode,
                 height=384, channels=4):
    packets, keyframes = [], []
    batch_size = 3 if batch_pulls else 1
    frame_count = 24 if dashboard else 12
    for start in range(0, frame_count, batch_size):
        if start == 6:
            send_chunks(start_socket, media(112), chunk_size)
            expect(start_socket, "media", 113)
        expect_idle(stream)
        send_chunks(stream, media(114, extra) * batch_size, chunk_size)
        for index in range(start, start + batch_size):
            packet, types = read_video(stream)
            if index in {0, 6}:
                require_startup_order(types)
            if 5 in types:
                keyframes.append(index)
            packets.append(packet)
    if dashboard:
        for channel in (ctrl, data):
            expect(channel, "pxc", 0x70000000)
            send_chunks(channel, pxc(0x70000001), chunk_size)
        expect_idle(stream)
        stream.settimeout(12)
    expect_closed(stream)
    decoded = inspect_video(inspector, packets, height)
    return {"mode": mode, "result": "PASS", "channels": channels, "video_frames": frame_count,
            "keyframes": keyframes, "decoded_frames": len(decoded["images"]), "pull_only": True}


def verify_endurance(stream, control, ctrl, data, inspector, minutes):
    # Two full 44-position marker cycles per decode. Never retain the whole run.
    started = time.monotonic()
    count = 0
    starts = 2
    packets = []
    last_received = None
    max_gap = 0.0
    next_report = started + 60
    while time.monotonic() - started < minutes * 60 - 1:
        for channel in select.select([ctrl, data], [], [], 0)[0]:
            expect(channel, "pxc", 0x70000000)
            channel.sendall(pxc(0x70000001))
        if len(packets) in (0, 6):
            control.sendall(media(112))
            expect(control, "media", 113)
            starts += 1
        stream.sendall(media(114))
        packet, types = read_video(stream)
        received = time.monotonic()
        if last_received is not None:
            max_gap = max(max_gap, received - last_received)
        last_received = received
        if len(packets) in (0, 6):
            require_startup_order(types)
        packets.append(packet)
        count += 1
        if len(packets) == 88:
            inspect_video(inspector, packets, 400)
            packets.clear()
            if received >= next_report:
                print(f"Loopback {int(received - started)} s, {count} decoded frames, {starts} starts",
                      file=sys.stderr, flush=True)
                next_report += 60
    stream.settimeout(6)
    expect_closed(stream)
    if packets:
        inspect_video(inspector, packets, 400, min_keyframes=1)
    return {"mode": "dashboard-loopback", "result": "PASS", "channels": 4, "video_frames": count,
            "decoded_frames": count, "media_starts": starts, "pull_only": True,
            "max_gap_ms": round(max_gap * 1000)}


def serve_stall(ctrl, data, stream, control):
    started = time.monotonic()
    deadline = started + 18
    replies = 0
    active = [ctrl, data, stream, control]
    while active and time.monotonic() < deadline:
        for channel in select.select(active, [], [], min(0.25, max(0, deadline - time.monotonic())))[0]:
            if channel in (ctrl, data):
                # A clean EOF is allowed only between complete heartbeat frames.
                if not channel.recv(1, socket.MSG_PEEK):
                    active.remove(channel)
                    continue
                expect(channel, "pxc", 0x70000000)
                channel.sendall(pxc(0x70000001))
                replies += 1
            else:
                if channel.recv(1):
                    raise PeerError("unexpected stalled media")
                active.remove(channel)
    if active or replies < 2 or time.monotonic() - started < 9:
        raise PeerError("missing sustained video stall or heartbeat replies")


def recovery_pulls(stream, control, ctrl, data, inspector, scenario, attempt):
    # Each connection starts a fresh encoder sequence.
    if scenario == "early":
        stream.close()
        return 0
    packets = []
    for index in range(8):
        for channel in select.select([ctrl, data], [], [], 0)[0]:
            expect(channel, "pxc", 0x70000000)
            channel.sendall(pxc(0x70000001))
        stream.sendall(media(114))
        packet, types = read_video(stream)
        if index == 0:
            require_startup_order(types)
        packets.append(packet)
    inspect_video(inspector, packets, 400, min_keyframes=1)
    if scenario == "stall" and attempt == 1:
        # Keep PXC alive while withholding pulls until the client watchdog fires.
        serve_stall(ctrl, data, stream, control)
    elif scenario in ("resume", "stall") and attempt == 2:
        # Stop is issued one second after the first successful write.
        deadline = time.monotonic() + 8
        stream.settimeout(max(0.1, deadline - time.monotonic()))
        expect_closed(stream)
    else:
        stream.close()
    return len(packets)


def nav4_pulls(stream, control, ctrl, data, seconds, scenario, inspect_batch):
    if scenario not in ("live", "day", "gps", "disconnect", "stall") or seconds <= 0:
        raise PeerError("invalid NAV-4 scenario or duration")
    started = time.monotonic()
    next_pull = started
    last_received = None
    max_gap = 0.0
    count = starts = 0
    packets = []
    expect_idle(stream)
    while time.monotonic() - started < seconds:
        for channel in select.select([ctrl, data], [], [], 0)[0]:
            expect(channel, "pxc", 0x70000000)
            channel.sendall(pxc(0x70000001))
        delay = next_pull - time.monotonic()
        if delay > 0:
            time.sleep(min(delay, max(0, started + seconds - time.monotonic())))
        if time.monotonic() - started >= seconds:
            break
        if count % 40 in (0, 6):
            control.sendall(media(112))
            expect(control, "media", 113)
            starts += 1
        stream.sendall(media(114))
        packet, types = read_video(stream)
        received = time.monotonic()
        if last_received is not None:
            max_gap = max(max_gap, received - last_received)
        last_received = received
        if count % 40 in (0, 6):
            require_startup_order(types)
        packets.append(packet)
        count += 1
        if len(packets) == 40:
            inspect_batch(packets)
            packets = []
        if count == 12 and scenario in ("disconnect", "stall"):
            if packets:
                inspect_batch(packets)
                packets = []
            if scenario == "stall":
                serve_stall(ctrl, data, stream, control)
            else:
                stream.close()
            break
        next_pull = max(next_pull + 0.1, received)
    if packets:
        inspect_batch(packets)
    return {"video_frames": count, "max_gap_ms": round(max_gap * 1000),
            "media_starts": starts, "elapsed_seconds": time.monotonic() - started}


def run(bind, phone, ports, chunk_size=3, fault="none", video=False, inspector=None, batch_pulls=False,
        dashboard=False, nk_route=None, minutes=None, recovery=None, attempt=1, listener=None, nav4=None):
    if nav4 is not None:
        if (not callable(nav4) or bind != "127.0.0.1" or phone != bind or nk_route != "split"
                or not dashboard or not video or fault != "none" or minutes is not None or recovery is not None):
            raise PeerError("NAV-4 requires a split loopback dashboard")
        if listener is not None and listener.getsockname() != (bind, ports[0]):
            raise PeerError("invalid NAV-4 listener")
    if recovery is not None or (listener is not None and nav4 is None):
        if (recovery not in ("resume", "twice", "disabled", "stop", "early", "stall", "timeout")
                or attempt not in (1, 2) or listener is None
                or bind != "127.0.0.1" or phone != bind or nk_route != "split"
                or not dashboard or not video or fault != "none" or minutes is not None):
            raise PeerError("recovery requires a split loopback dashboard")
        if listener.getsockname() != (bind, ports[0]) or len(set(ports)) != 4:
            raise PeerError("invalid recovery listener or ports")
    if minutes is not None and (nk_route != "split" or minutes not in (1, 30)):
        raise PeerError("endurance requires a split loopback dashboard")
    if nk_route and not dashboard:
        raise PeerError("450NK route requires dashboard mode")
    if dashboard and (bind != "127.0.0.1" or phone != bind or not video or fault != "none"):
        raise PeerError("dashboard profile requires loopback video")
    mode = "dashboard-loopback" if dashboard else "synthetic-no-crypto"
    wake_port, pxc_port, control_port, data_port = ports
    with ExitStack() as stack:
        if listener is None:
            server = stack.enter_context(socket.socket(socket.AF_INET, socket.SOCK_STREAM))
            server.settimeout(8)
            server.bind((bind, wake_port))
            server.listen(1)
            print(json.dumps({"event": "listening", "mode": mode}), flush=True)
        else:
            if bind != "127.0.0.1" or phone != bind or nk_route != "split" or not dashboard or not video:
                raise PeerError("recovery requires split loopback")
            server = listener
            server.settimeout(12)
        wake, _ = server.accept()
        stack.enter_context(wake)
        wake.settimeout(4)
        command, body, _ = read_pxc(wake)
        if command != 0x70000010 or json.loads(body) != {
            "phoneType": "Android", "packageName": "com.cfmoto.cfmotointernational"
        }:
            raise PeerError("unexpected wake request")
        if recovery == "timeout" and attempt == 2:
            wake.settimeout(25)
            expect_closed(wake)
            return 0
        if fault == "stalled-wake":
            wake.settimeout(35)
            expect_closed(wake)
            return {"mode": "synthetic-no-crypto", "result": "fault-delivered", "fault": fault}
        if recovery and attempt == 2:
            time.sleep(0.4)
        if fault != "delayed-wake":
            send_chunks(wake, pxc(0x70000011, json_body({"status": fault != "reject-wake"})), chunk_size)
        if fault == "reject-wake":
            expect_closed(wake)
            return {"mode": "synthetic-no-crypto", "result": "fault-delivered", "fault": fault}

        def callback(port):
            connection = stack.enter_context(socket.create_connection((phone, port), timeout=4))
            connection.settimeout(4)
            return connection

        ctrl = callback(pxc_port)
        if fault in {"oversized-pxc", "truncated-pxc"}:
            total = 1024 * 1024 + 1
            packet = struct.pack("<IIII", 0x10000, total, 0x10000 ^ total, 0) if fault == "oversized-pxc" else pxc(0x10000)[:12]
            send_chunks(ctrl, packet, chunk_size)
            if fault == "truncated-pxc":
                ctrl.shutdown(socket.SHUT_WR)
            expect_closed(ctrl)
            return {"mode": "synthetic-no-crypto", "result": "fault-delivered", "fault": fault}
        if fault == "bad-xor":
            packet = bytearray(pxc(0x10000))
            packet[8] ^= 1
            send_chunks(ctrl, packet, chunk_size)
            expect_closed(ctrl)
            return {"mode": "synthetic-no-crypto", "result": "fault-delivered", "fault": fault}
        if fault == "disconnect":
            ctrl.close()
            expect_closed(wake)
            return {"mode": "synthetic-no-crypto", "result": "fault-delivered", "fault": fault}

        send_chunks(ctrl, pxc(0x10000) + pxc(0x70000000), chunk_size)
        expect(ctrl, "pxc", 0x10001)
        expect(ctrl, "pxc", 0x70000001)
        if fault == "unknown-command":
            send_chunks(ctrl, pxc(0x33333), chunk_size)
            expect_closed(ctrl)
            return {"mode": "synthetic-no-crypto", "result": "fault-delivered", "fault": fault}
        data = ctrl
        if fault != "missing-channel" and not nk_route:
            data = callback(pxc_port)
            if fault == "duplicate-channel":
                send_chunks(data, pxc(0x10000), chunk_size)
                expect_closed(data)
                return {"mode": "synthetic-no-crypto", "result": "fault-delivered", "fault": fault}
            send_chunks(data, pxc(0x20000) + pxc(0x70000000), chunk_size)
            expect(data, "pxc", 0x20001)
            expect(data, "pxc", 0x70000001)
        if fault == "delayed-wake":
            # Both PXC selectors have already been acknowledged before wake acceptance.
            send_chunks(wake, pxc(0x70000011, json_body({"status": True})), chunk_size)
        if fault in {"early-start", "early-pull"}:
            stream = callback(data_port)
            send_chunks(stream, media(112 if fault == "early-start" else 114), chunk_size)
            expect_closed(stream)
            return {"mode": "synthetic-no-crypto", "result": "fault-delivered", "fault": fault}

        send_chunks(ctrl, pxc(0x10010, json_body({"HUID": "SYNTHETIC-HU-0001"})), chunk_size)
        identity = json.loads(expect(ctrl, "pxc", 0x10011, None))
        if dashboard:
            if not (identity.get("phoneBrand") == "Apple" and identity.get("phoneModel") == "iPhone"
                    and identity.get("pubkey") and identity.get("encryptedHUID")
                    and identity.get("supportH264IFrame") is True):
                raise PeerError("unexpected dashboard identity")
        elif identity != {"profile": "synthetic-no-crypto", "phoneUUID": "SYNTHETIC-PHONE",
                        "supportH264IFrame": True, "supportFunction": 0}:
            raise PeerError("unexpected synthetic identity")
        # Invented nonempty request exercises the 450NK path without capturing bike data.
        speed_query = bytes([0, 255, 2]) if dashboard else b""
        send_chunks(ctrl, pxc(0x10690, speed_query), chunk_size)
        expect(ctrl, "pxc", 0x10691)
        if nk_route:
            # Owner-observed order and numeric fields. All other bytes are synthetic.
            data = callback(pxc_port)
            send_chunks(data, pxc(0x20000), chunk_size)
            expect(data, "pxc", 0x20001)
            for channel, command in [(ctrl, 0x10470), (ctrl, 0x10450), (ctrl, 0x103b0), (data, 0x104a0)]:
                send_chunks(channel, pxc(command), chunk_size)
                expect(channel, "pxc", command + 1)
            control = callback(control_port)
            capture = bytearray(204)
            struct.pack_into("<HHiii", capture, 0, 800, 400, 0, 2, 2)
            # Coalesce two starts before the first 113 can drain, or fragment
            # the same exchange byte by byte. Neither start may push video.
            send_chunks(control, media(16, capture) + media(112) * 2, chunk_size)
            expect(control, "media", 17, struct.pack("<iHHB", 2, 800, 400, 0))
            expect(control, "media", 113)
            expect(control, "media", 113)
            expect_idle(control)
            stream = control if nk_route == "control" else callback(data_port)
            if nav4 is not None:
                return nav4(stream, control, ctrl, data)
            if recovery:
                return recovery_pulls(stream, control, ctrl, data, inspector, recovery, attempt)
            if minutes:
                return verify_endurance(stream, control, ctrl, data, inspector, minutes)
            return verify_pulls(stream, control, ctrl, data, inspector, batch_pulls, chunk_size, True, b"", mode,
                                height=400, channels=3 if stream is control else 4)
        if dashboard:
            # Invented bodies. Require empty replies in order before allowing CHECK_SN.
            notifications = [(0x103b0, b"fixture"), (0x10470, bytes([255, 0, 66])), (0x10450, b""),
                             (0x10430, b""), (0x10460, b"{}"), (0x10750, b""), (0x10750, b"")]
            send_chunks(ctrl, b"".join(pxc(code, body) for code, body in notifications), chunk_size)
            for reply in (0x103b1, 0x10471, 0x10451, 0x10431, 0x10461, 0x10751, 0x10751):
                expect(ctrl, "pxc", reply)
            send_chunks(data, pxc(0x10780, b"{}") + pxc(0x104a0, b"fixture"), chunk_size)
            expect(data, "pxc", 0x10781)
            expect(data, "pxc", 0x104a1)
        # Reproduce the observed 4/9 order on one run. CHECK_SN may arrive later.
        control = None
        if dashboard and batch_pulls:
            control = callback(control_port)
            capture = bytearray(32)
            struct.pack_into("<HHii", capture, 0, 800, 386, 0, 0)
            capture[29] = 1
            send_chunks(control, media(16, capture, token=-123), chunk_size)
            expect(control, "media", 17, struct.pack("<iHHB", 2, 800, 384, 1))
        send_chunks(data, pxc(0x103e0, json_body({"sn": "SYNTHETIC-SN-0001", "client_set": "easy_conn"})), chunk_size)
        expect(data, "pxc", 0x103e1)
        result = json.loads(expect(data, "pxc", 0x201c0, None))
        if result != {"isOk": True, "errCode": 0, "errMsg": "", "id": "SYNTHETIC-SN-0001", "client_set": "easy_conn"}:
            raise PeerError("unexpected CHECK_SN result")
        send_chunks(data, pxc(0x201c1, b"{}" if dashboard else b""), chunk_size)
        if dashboard:
            clock = struct.pack("<iiii", -2, 11, 2, 0) + b"2026-10-04 13:12:11.456000000"
            send_chunks(data, pxc(0x103a0, b"fixture") + pxc(0x10020, b"{}") +
                        pxc(0x10040, b"{}") + pxc(0x10600, clock), chunk_size)
            expect(data, "pxc", 0x103a1)
            expect(data, "pxc", 0x10021)
            expect(data, "pxc", 0x10041)
            expect(data, "pxc", 0x10601, clock)

        configured = control is not None
        if not configured:
            control = callback(control_port)
        if fault == "duplicate-media":
            duplicate = callback(control_port)
            expect_closed(duplicate)
            return {"mode": "synthetic-no-crypto", "result": "fault-delivered", "fault": fault}
        capture = bytearray(32)
        struct.pack_into("<HHii", capture, 0, 800, 386, 30000 if dashboard else 30, 2)
        capture[29] = 1
        extra = b"fixture" if dashboard else b""
        if dashboard and not batch_pulls:
            capture = capture[:12]
        version = (media(48, extra, token=42), 49, struct.pack("<ii", 3, 1))
        config = (media(16, capture, token=-123), 17, struct.pack("<iHHB", 2, 800, 384, int(len(capture) >= 30)))
        requests = [version] if configured else ([config, version] if dashboard else [version, config])
        send_chunks(control, b"".join(packet for packet, _, _ in requests), chunk_size)
        for _, reply, payload in requests:
            expect(control, "media", reply, payload)
        send_chunks(control, media(96, json_body({"fixture": True})) + media(64, extra) + media(128, extra), chunk_size)
        expect(control, "media", 97, json_body({"state": 0}))
        expect(control, "media", 65)
        expect(control, "media", 129)

        stream = callback(data_port)
        if video:
            expect_idle(stream)
        send_chunks(stream, media(112, extra), chunk_size)
        if fault == "missing-channel":
            # Every capability is valid, but CAR_DATA was never selected.
            expect_closed(stream)
            return {"mode": "synthetic-no-crypto", "result": "fault-delivered", "fault": fault}
        expect(stream, "media", 113)
        if video:
            return verify_pulls(stream, stream, ctrl, data, inspector, batch_pulls, chunk_size, dashboard, extra, mode)
        send_chunks(stream, media(114), chunk_size)
        # The host probe has no frame source: a pull must not fabricate a frame/reply.
        expect_closed(stream)
        return {"mode": "synthetic-no-crypto", "result": "PASS", "channels": 4, "video_frames": 0}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--bind", default="127.0.0.1")
    parser.add_argument("--phone", default="127.0.0.1")
    parser.add_argument("--ports", type=int, nargs=4, default=[10930, 10922, 10921, 10920],
                        metavar=("WAKE", "PXC", "CONTROL", "DATA"))
    parser.add_argument("--chunk-size", type=int, default=3)
    parser.add_argument("--nk-route", choices=["control", "split"])
    parser.add_argument("--minutes", type=int, choices=[1, 30])
    parser.add_argument("--dashboard", action="store_true", help="Exercise the dashboard client on loopback only")
    parser.add_argument("--video", action="store_true")
    parser.add_argument("--batch-pulls", action="store_true")
    parser.add_argument("--inspector", help="Independent native decoder executable (required with --video)")
    parser.add_argument("--fault", choices=["none", "delayed-wake", "reject-wake", "bad-xor", "oversized-pxc",
                                           "truncated-pxc", "unknown-command", "duplicate-channel", "duplicate-media", "missing-channel",
                                           "early-start", "early-pull", "disconnect", "stalled-wake"], default="none")
    args = parser.parse_args()
    if args.chunk_size < 1 or any(not 0 < port < 65536 for port in args.ports) or len(set(args.ports)) != 4:
        parser.error("positive chunk size and four distinct valid ports required")
    if args.video and (not args.inspector or args.fault not in {"none", "delayed-wake"}):
        parser.error("video mode requires an inspector and the none/delayed-wake fault case")
    if args.batch_pulls and not args.video:
        parser.error("batched pulls require video mode")
    try:
        print(json.dumps(run(args.bind, args.phone, args.ports, args.chunk_size, args.fault, args.video, args.inspector, args.batch_pulls, args.dashboard, args.nk_route, args.minutes), sort_keys=True))
    except (PeerError, OSError, ValueError, struct.error, subprocess.TimeoutExpired):
        print("SIMULATOR FAIL: invalid or incomplete synthetic exchange")
        return 1
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
