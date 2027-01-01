"""Temporary, address-specific Bonjour advertisement for the NAV-0 test."""

from contextlib import contextmanager
import ipaddress
import os
import re
import secrets
import selectors
import subprocess
import sys
import time


_PRIVATE = tuple(ipaddress.IPv4Network(net) for net in ("10.0.0.0/8", "172.16.0.0/12", "192.168.0.0/16"))
_DNS_SD = "/usr/bin/dns-sd"
_TYPE = "_easyconn._tcp"
_DOMAIN = "local."
_PORT = "10930"


def _stop(process):
    if process is None:
        return
    try:
        if process.poll() is None:
            process.terminate()
            try:
                process.wait(timeout=1)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=1)
    finally:
        if process.stdout is not None:
            process.stdout.close()


def _start(arguments):
    return subprocess.Popen([_DNS_SD, *arguments], stdin=subprocess.DEVNULL,
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, bufsize=0)


def _wait_for(process, matches, deadline):
    """Read bounded output until a complete matching line arrives."""
    pending = b""
    with selectors.DefaultSelector() as selector:
        selector.register(process.stdout, selectors.EVENT_READ)
        while time.monotonic() < deadline:
            remaining = deadline - time.monotonic()
            if remaining <= 0 or not selector.select(remaining):
                break
            chunk = os.read(process.stdout.fileno(), 4096)
            if not chunk:
                break
            pending += chunk
            if len(pending) > 65536:
                break
            while b"\n" in pending:
                line, pending = pending.split(b"\n", 1)
                if matches(line.decode("utf-8", errors="replace")):
                    return
    raise RuntimeError("Bonjour registration or resolution did not complete")


def _address_reply(line, host, address):
    fields = line.split()
    return ("Add" in fields and address in fields and
            any(field.lower().rstrip(".") == host.lower().rstrip(".") for field in fields))


@contextmanager
def advertise(address, code):
    """Publish only the selected IPv4 address; yield the live dns-sd process.

    The caller supplies its private Wi-Fi address and monitors the process.
    No subprocess output is forwarded to the terminal.
    """
    if sys.platform != "darwin":
        raise RuntimeError("Bonjour advertisement requires macOS")
    try:
        ip = ipaddress.IPv4Address(address)
    except (ValueError, TypeError):
        raise ValueError("A private IPv4 address is required") from None
    if not any(ip in network for network in _PRIVATE) or str(ip) != address:
        raise ValueError("A private IPv4 address is required")
    if not isinstance(code, str) or re.fullmatch(r"[0-9A-F]{6}", code) is None:
        raise ValueError("A six-character uppercase hexadecimal code is required")

    name = "OpenCFMoto-NAV-" + code
    host = "opencfmoto-nav-" + secrets.token_hex(8) + ".local."
    deadline = time.monotonic() + 10
    registration = lookup = address_lookup = None
    try:
        try:
            registration = _start(["-P", name, _TYPE, _DOMAIN, _PORT, host, address])
            _wait_for(registration, lambda line: "Name now registered and active" in line, deadline)
            lookup = _start(["-L", name, _TYPE, _DOMAIN])
            endpoint = host.lower() + ":" + _PORT
            _wait_for(lookup, lambda line: name in line and endpoint in line.lower(), deadline)
            _stop(lookup)
            lookup = None
            address_lookup = _start(["-G", "v4", host])
            _wait_for(address_lookup, lambda line: _address_reply(line, host, address), deadline)
            _stop(address_lookup)
            address_lookup = None
            if registration.poll() is not None:
                raise RuntimeError("Bonjour registration stopped")
        except OSError:
            raise RuntimeError("Could not start or verify Bonjour registration") from None
        yield registration
    finally:
        try:
            _stop(address_lookup)
        finally:
            try:
                _stop(lookup)
            finally:
                _stop(registration)
