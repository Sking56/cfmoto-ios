"""Actual host TLS/pin/token, bounded synthetic capture pipeline and independent decode."""
import json
from pathlib import Path
import ssl
import subprocess
import sys
import threading
import time

sys.path.insert(0, str(Path(__file__).resolve().parent / "DashSimulator"))
from capture_receiver import CaptureServer, exact

ROOT = Path(__file__).resolve().parents[1]


def case(nv12=False, wrong_pin=False, wrong_token=False, fragment_commands=False, preview=False):
    server = CaptureServer("127.0.0.1", loopback=True)
    result = {}

    def receive():
        try:
            result["decoded"] = server.run(ROOT / "build/SwiftPM/debug/VideoInspector", duration=8, maximum_frames=12, accepted_timeout=10,
                                           synthetic_fixture=nv12 and not preview, fragment_commands=fragment_commands, preview=preview)
        except (OSError, ValueError, EOFError, TimeoutError, ssl.SSLError) as error:
            result["rejected"] = type(error).__name__

    thread = threading.Thread(target=receive)
    thread.start()
    try:
        code = server.code
        if wrong_pin:
            code = code.replace(server.pin, "00" * 32)
        if wrong_token:
            code = code.rsplit("/", 1)[0] + "/" + "00" * 16
        command = [str(ROOT / "build/SwiftPM/debug/CaptureProbe")]
        if nv12:
            command.append("--nv12")
        sender = subprocess.run(command, input=code, capture_output=True, text=True, timeout=25)
        thread.join(timeout=15)
        if thread.is_alive():
            raise RuntimeError("Receiver test failed to terminate")
        if sender.returncode != 0:
            raise RuntimeError("Synthetic capture client failed (credential output withheld)")
        counters = json.loads(sender.stdout)
        if wrong_pin or wrong_token:
            if "rejected" not in result or counters["sent"] != 0 or counters["queued"] != 0:
                raise RuntimeError("Authentication failure did not close/purge before media transmission")
        elif result.get("decoded", {}).get("decoded") != 12 or counters["sent"] != 12 or counters["queued"] != 0:
            raise RuntimeError("Missing independently decoded host capture frames or terminal purge")
        print(f"PASS: host TLS capture fixture; nv12={nv12}, wrong_pin={wrong_pin}, wrong_token={wrong_token}, fragmented={fragment_commands}, preview={preview}; no media saved")
    finally:
        server.close()
        thread.join(timeout=12)


def protocol_fault(fault):
    server = CaptureServer("127.0.0.1", loopback=True)
    result = {}

    def receive():
        try:
            server.listener.settimeout(10)
            raw, _ = server.listener.accept()
            raw.settimeout(10)
            with raw, server.context.wrap_socket(raw, server_side=True) as connection:
                if exact(connection, 20, time.monotonic() + 10) != b"CPR1" + server.token:
                    raise ValueError("Fixture authentication")
                if fault == "bad-ready":
                    connection.sendall(b"BAD1")
                else:
                    connection.sendall(b"RDY1")
                    if fault == "unknown-command":
                        connection.sendall(b"NOPE")
                try:
                    connection.settimeout(15)
                    if connection.recv(1):
                        result["unexpected_media"] = True
                    else:
                        result["closed"] = True
                except EOFError:
                    result["closed"] = True
        except (OSError, ValueError, TimeoutError):
            result["failed"] = True

    thread = threading.Thread(target=receive)
    thread.start()
    try:
        sender = subprocess.run([str(ROOT / "build/SwiftPM/debug/CaptureProbe")], input=server.code,
                                capture_output=True, text=True, timeout=25)
        thread.join(timeout=16)
        if thread.is_alive() or sender.returncode != 0 or result != {"closed": True}:
            raise RuntimeError("Protocol fault fixture did not close cleanly (credentials withheld)")
        counters = json.loads(sender.stdout)
        if counters["sent"] != 0 or counters["queued"] != 0:
            raise RuntimeError("Protocol failure sent media or did not purge")
        print(f"PASS: capture TLS protocol fault={fault}; terminal purge and no unsolicited media")
    finally:
        server.close()
        thread.join(timeout=16)


def main():
    subprocess.run(["swift", "test", "--scratch-path", "build/SwiftPM"], cwd=ROOT, check=True)
    for arguments in [{}, {"nv12": True}, {"fragment_commands": True}, {"wrong_pin": True}, {"wrong_token": True},
                      {"preview": True}, {"nv12": True, "preview": True}]:
        case(**arguments)
    for fault in ["bad-ready", "unknown-command", "idle-deadline"]:
        protocol_fault(fault)
    print("PASS: host-only fixtures. Actual signed phone Wi-Fi/consent/map decode and visual content remain NOT RUN.")


if __name__ == "__main__":
    main()
