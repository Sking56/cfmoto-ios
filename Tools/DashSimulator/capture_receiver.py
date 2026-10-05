"""Finite, opt-in TLS receiver for capture tests. Never saves media or credentials."""
import argparse
import hashlib
import hmac
import ipaddress
import json
import os
from pathlib import Path
import secrets
import select
import socket
import ssl
import struct
import subprocess
import tempfile
import time

ROOT = Path(__file__).resolve().parents[2]


class PreviewClosed(Exception):
    """Fixed-category user stop, without image or arbitrary process output."""


class CaptureDurationExpired(TimeoutError):
    """Absolute duration limit, retaining only framing progress, never bytes."""

    def __init__(self, received_bytes):
        super().__init__("Capture duration expired")
        self.received_bytes = received_bytes


def valid_host(host, loopback=False):
    try:
        address = ipaddress.IPv4Address(host)
    except ipaddress.AddressValueError:
        return False
    networks = ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16")
    local = any(address in ipaddress.IPv4Network(network) for network in networks)
    return (host == "127.0.0.1" if loopback else local) and address.packed[-1] not in (0, 255)


def exact(connection, count, deadline):
    data = bytearray()
    while len(data) < count:
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise CaptureDurationExpired(len(data))
        connection.settimeout(min(10, remaining))
        try:
            chunk = connection.recv(count - len(data))
        except TimeoutError:
            if remaining <= 10 and time.monotonic() >= deadline:
                raise CaptureDurationExpired(len(data)) from None
            raise
        if not chunk:
            raise EOFError("Peer stopped")
        data.extend(chunk)
    return bytes(data)


def write_pipe(pipe, data, deadline):
    view = memoryview(data)
    while view:
        remaining = min(10, deadline - time.monotonic())
        if remaining <= 0 or not select.select([], [pipe], [], remaining)[1]:
            raise TimeoutError("Decoder write deadline")
        try:
            count = os.write(pipe.fileno(), view)
            if count <= 0:
                raise EOFError("Decoder stopped")
            view = view[count:]
        except BlockingIOError:
            continue


def read_line(pipe, deadline):
    line = bytearray()
    while len(line) < 512:
        remaining = min(10, deadline - time.monotonic())
        if remaining <= 0 or not select.select([pipe], [], [], remaining)[0]:
            raise TimeoutError("Decoder read deadline")
        byte = os.read(pipe.fileno(), 1)
        if not byte:
            raise EOFError("Decoder stopped")
        line.extend(byte)
        if byte == b"\n":
            return bytes(line)
    raise ValueError("Decoder response bound exceeded")


def display_code(code):
    # Keep the secret out of redirected stdout/stderr; no noninteractive fallback.
    with open("/dev/tty", "w", encoding="ascii") as terminal:
        if not os.isatty(terminal.fileno()):
            raise OSError("Interactive terminal required")
        terminal.write("Temporary receiver code (private; do not save/share):\n" + code + "\n")
        terminal.flush()


class CaptureServer:
    def __init__(self, host, port=0, loopback=False):
        if not valid_host(host, loopback):
            raise ValueError("Explicit private IPv4 Wi-Fi address required")
        self.temporary = tempfile.TemporaryDirectory(prefix="opencfmoto-tls-")
        self.listener = None
        self.stage = "waiting"
        self.decoded = 0
        self.started_at = time.monotonic()
        try:
            folder = Path(self.temporary.name)
            key, certificate = folder / "key.pem", folder / "certificate.pem"
            subprocess.run(["/usr/bin/openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes",
                            "-keyout", str(key), "-out", str(certificate), "-days", "1",
                            "-subj", "/CN=OpenCFMoto temporary capture receiver"],
                           check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=30)
            key.chmod(0o600)
            context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
            context.minimum_version = ssl.TLSVersion.TLSv1_2
            context.load_cert_chain(str(certificate), str(key))
            self.context = context
            der = ssl.PEM_cert_to_DER_cert(certificate.read_text(encoding="ascii"))
            self.pin = hashlib.sha256(der).hexdigest()
            self.token = secrets.token_bytes(16)
            listener = socket.socket(socket.AF_INET, socket.SOCK_STREAM)
            self.listener = listener
            listener.bind((host, port))
            listener.listen(1)
            self.code = f"cfmoto-capture-v1://{host}:{listener.getsockname()[1]}/{self.pin}/{self.token.hex()}"
        except BaseException:
            self.close()
            raise

    def close(self):
        if self.listener:
            self.listener.close()
            self.listener = None
        self.temporary.cleanup()

    def failure_report(self, error):
        # Categories only: exception text can include endpoints, paths or credentials.
        if isinstance(error, PreviewClosed):
            reason = "preview_closed"
        elif isinstance(error, ssl.SSLError):
            reason = "tls_error"
        elif isinstance(error, TimeoutError):
            reason = "timeout"
        elif isinstance(error, EOFError):
            reason = "peer_stopped"
        elif isinstance(error, subprocess.SubprocessError):
            reason = "decoder_process"
        elif isinstance(error, ValueError):
            reason = "invalid_data"
        else:
            reason = "io_error"
        return {"result": "STOPPED", "stage": self.stage, "reason": reason,
                "decoded": self.decoded, "elapsed_seconds": round(max(0, time.monotonic() - self.started_at), 3)}

    def run(self, inspector, duration=30, maximum_frames=900, accepted_timeout=90, synthetic_fixture=False, fragment_commands=False, preview=False):
        if preview and synthetic_fixture:
            raise ValueError("Preview cannot enable fixture pixel output")
        self.stage = "waiting"
        self.decoded = 0
        self.started_at = time.monotonic()
        self.listener.settimeout(accepted_timeout)
        raw, _ = self.listener.accept()
        process = None
        decoded = 0
        fixture_values = set()
        deadline = time.monotonic() + duration
        try:
            self.stage = "tls"
            raw.settimeout(10)
            with self.context.wrap_socket(raw, server_side=True) as connection:
                def command(value):
                    for offset in range(0, len(value), 1 if fragment_commands else 4):
                        connection.sendall(value[offset:offset + (1 if fragment_commands else 4)])

                self.stage = "authentication"
                if not hmac.compare_digest(exact(connection, 20, deadline), b"CPR1" + self.token):
                    raise ValueError("Authentication rejected")
                command(b"RDY1")
                inspector_command = [str(inspector), "--capture"]
                if synthetic_fixture:
                    inspector_command.append("--fixture")
                if preview:
                    inspector_command.append("--preview")
                self.stage = "decoder_start"
                process = subprocess.Popen(inspector_command, stdin=subprocess.PIPE,
                                           stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0)
                os.set_blocking(process.stdin.fileno(), False)
                while decoded < maximum_frames and time.monotonic() < deadline:
                    if preview and process.poll() == 2:
                        raise PreviewClosed()
                    self.stage = "pull"
                    command(b"NEXT")
                    self.stage = "media_header"
                    try:
                        header = exact(connection, 4, deadline)
                    except CaptureDurationExpired as error:
                        # Complete only at a clean frame boundary after validated media.
                        if error.received_bytes == 0 and decoded > 0:
                            break
                        raise
                    length = struct.unpack("<I", header)[0]
                    if length == 0:
                        time.sleep(1 / 30)
                        continue
                    if length > 1_048_576:
                        raise ValueError("Media bound exceeded")
                    self.stage = "media_body"
                    unit = exact(connection, length, deadline)
                    self.stage = "decoder_write"
                    write_pipe(process.stdin, header + unit, deadline)
                    # One decode acknowledgment before the next pull bounds all receiver work.
                    self.stage = "decoder_read"
                    try:
                        line = read_line(process.stdout, deadline)
                    except EOFError:
                        if preview and process.wait(timeout=1) == 2:
                            raise PreviewClosed() from None
                        raise
                    self.stage = "decoder_summary"
                    summary = json.loads(line)
                    decoded += 1
                    if synthetic_fixture:
                        colors = summary.pop("colors", None)
                        if not isinstance(colors, list) or len(colors) != 3 or any(len(color) != 3 or max(color) - min(color) > 8 for color in colors):
                            raise ValueError("NV12 synthetic grayscale fixture mismatch")
                        fixture_values.add(colors[0][0])
                    if summary != {"decoded": decoded, "width": 800, "height": 384}:
                        raise ValueError("Decoder rejected media")
                    self.decoded = decoded
                    del unit
                self.stage = "receiver_stop"
                command(b"STOP")
                self.stage = "decoder_finish"
                process.stdin.close()
                if process.wait(timeout=10) != 0 or decoded == 0:
                    raise ValueError("No independently decoded frames")
                if synthetic_fixture and len(fixture_values) < 2:
                    raise ValueError("NV12 synthetic fixture did not change")
                return {"result": "PASS", "decoded": decoded, "width": 800, "height": 384}
        except (OSError, ValueError, EOFError, TimeoutError, subprocess.SubprocessError):
            if preview and process is not None and process.poll() == 2:
                raise PreviewClosed() from None
            raise
        finally:
            raw.close()
            if process:
                if process.poll() is None:
                    process.kill()
                    process.wait(timeout=10)
                if process.stdin and not process.stdin.closed:
                    process.stdin.close()
                process.stdout.close()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--host", required=True, help="Mac's private IPv4 Wi-Fi address")
    parser.add_argument("--port", type=int, default=0)
    parser.add_argument("--seconds", type=int, default=30, choices=range(5, 61), metavar="5..60")
    parser.add_argument("--inspector", type=Path, required=True)
    parser.add_argument("--preview", action="store_true", help="Display decoded content in a live Mac window, without recording")
    parser.add_argument("--show-code", action="store_true", help="Explicitly display the secret in an interactive terminal, never stdout/stderr")
    args = parser.parse_args()
    if not args.show_code:
        print("An interactive terminal and explicit --show-code are required. No receiver started.")
        return 2
    server = CaptureServer(args.host, args.port)
    try:
        display_code(server.code)
        print("Waiting for one phone. Screen content will be " +
              ("displayed live on this Mac, never recorded." if args.preview else "decoded in memory, not displayed or recorded."), flush=True)
        print(json.dumps(server.run(args.inspector, duration=args.seconds, preview=args.preview)), flush=True)
    except (OSError, ValueError, EOFError, TimeoutError, subprocess.SubprocessError, PreviewClosed) as error:
        print("STOPPED: receiver/authentication/decode deadline or peer stop; no recording was saved.")
        print(json.dumps(server.failure_report(error)))
        return 1
    finally:
        server.close()
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
