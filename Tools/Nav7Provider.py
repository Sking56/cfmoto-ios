#!/usr/bin/env python3
"""Opt-in acquisition of one OpenFreeMap vector tile for NAV-7."""
import argparse
import gzip
import io
import json
from pathlib import Path
import sys
import urllib.error
import urllib.parse
import urllib.request

TILEJSON = "https://tiles.openfreemap.org/planet"
HOST = "tiles.openfreemap.org"
USER_AGENT = "OpenCFMoto-Nav7/0.1 (+https://github.com/Sking56/cfmoto-ios)"
OUTPUT = Path(__file__).resolve().parents[1] / "build/Nav7/sample.pbf"
JSON_LIMIT = 1024 * 1024
TILE_LIMIT = 16 * 1024 * 1024
ATTRIBUTION = "© OpenMapTiles (https://openmaptiles.org/) · © OpenStreetMap contributors (https://www.openstreetmap.org/copyright) · OpenFreeMap (https://openfreemap.org/)"


def validate_url(url):
    if not isinstance(url, str) or any(ord(c) <= 32 or ord(c) == 127 for c in url):
        raise ValueError("Invalid URL")
    parts = urllib.parse.urlsplit(url)
    if (parts.scheme != "https" or parts.netloc != HOST or parts.fragment
            or parts.username is not None or parts.password is not None):
        raise ValueError("Untrusted tile host")
    return url


class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, req, fp, code, msg, headers, newurl):
        raise ValueError("Redirects are disabled")


def unpack(data, limit):
    if len(data) > limit:
        raise ValueError("Response too large")
    if data.startswith(b"\x1f\x8b"):
        with gzip.GzipFile(fileobj=io.BytesIO(data)) as stream:
            data = stream.read(limit + 1)
        if len(data) > limit:
            raise ValueError("Decompressed response too large")
    return data


def fetch(url, limit):
    request = urllib.request.Request(validate_url(url), headers={
        "User-Agent": USER_AGENT, "Accept-Encoding": "gzip"})
    opener = urllib.request.build_opener(NoRedirect())
    with opener.open(request, timeout=30) as response:
        validate_url(response.geturl())
        length = response.headers.get("Content-Length")
        if length is not None and int(length) > limit:
            raise ValueError("Response too large")
        return unpack(response.read(limit + 1), limit)


def tile_url(document):
    if not isinstance(document, dict):
        raise ValueError("Invalid TileJSON")
    templates = document.get("tiles")
    if not isinstance(templates, list) or not templates:
        raise ValueError("Missing tile template")
    template = templates[0]
    if not isinstance(template, str) or not all(
            token in template for token in ("{z}", "{x}", "{y}")):
        raise ValueError("Invalid tile template")
    url = template.replace("{z}", "14").replace("{x}", "2621").replace("{y}", "6332")
    if "{" in url or "}" in url:
        raise ValueError("Unsupported tile template")
    if document.get("scheme", "xyz") != "xyz":
        raise ValueError("Unsupported tile scheme")
    return validate_url(url)


def download(output=OUTPUT):
    if output.exists():
        with output.open("rb") as stream:
            data = stream.read(TILE_LIMIT + 1)
        if not data or len(data) > TILE_LIMIT or data.startswith(b"\x1f\x8b"):
            raise ValueError("Invalid cached tile")
        return output
    document = json.loads(fetch(TILEJSON, JSON_LIMIT))
    data = fetch(tile_url(document), TILE_LIMIT)
    if not data:
        raise ValueError("Empty tile")
    output.parent.mkdir(parents=True, exist_ok=True)
    # Exclusive creation avoids overwriting a tile produced concurrently.
    with output.open("xb") as stream:
        stream.write(data)
    return output


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--download", action="store_true",
                        help="Allow downloading the fixed tile if it is not cached")
    args = parser.parse_args(argv)
    if not args.download:
        parser.error("--download is required to opt in")
    try:
        path = download()
    except (OSError, ValueError, EOFError, urllib.error.URLError) as error:
        print(f"Nav7: {error}", file=sys.stderr)
        return 1
    print(f"{path}\n{ATTRIBUTION}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
