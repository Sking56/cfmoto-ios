"""Offline tests for the opt-in NAV-7 tile provider."""
import gzip
import io
import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import Nav7Provider as nav

TEMPLATE = "https://tiles.openfreemap.org/planet/example/{z}/{x}/{y}.pbf"


class ProviderTests(unittest.TestCase):
    def test_template_and_host(self):
        self.assertEqual(nav.tile_url({"tiles": [TEMPLATE]}),
                         "https://tiles.openfreemap.org/planet/example/14/2621/6332.pbf")
        for url in ("http://tiles.openfreemap.org/a", "https://evil.test/a",
                    "https://tiles.openfreemap.org.evil.test/a",
                    "https://user@tiles.openfreemap.org/a",
                    "https://tiles.openfreemap.org:443/a", "https://tiles.openfreemap.org/a#x"):
            with self.subTest(url=url), self.assertRaises(ValueError):
                nav.validate_url(url)
        for doc in ({}, {"tiles": ["https://evil.test/{z}/{x}/{y}"]},
                    {"tiles": [TEMPLATE], "scheme": "tms"}, {"tiles": ["{z}/{x}"]}):
            with self.subTest(doc=doc), self.assertRaises(ValueError):
                nav.tile_url(doc)

    def test_gzip_limits(self):
        self.assertEqual(nav.unpack(gzip.compress(b"abc"), 100), b"abc")
        with self.assertRaises(ValueError):
            nav.unpack(gzip.compress(b"x" * 1000), 100)
        with self.assertRaises(ValueError):
            nav.unpack(b"x" * 101, 100)
        with self.assertRaises((OSError, EOFError)):
            nav.unpack(b"\x1f\x8bgarbage", 100)

    def test_redirect_blocked(self):
        with self.assertRaises(ValueError):
            nav.NoRedirect().redirect_request(None, None, 302, "", {}, "https://evil.test")

    def test_download_and_offline_reuse(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "build/Nav7/sample.pbf"
            with patch.object(nav, "fetch", side_effect=[
                    json.dumps({"tiles": [TEMPLATE]}).encode(), b"raw-mvt"]) as fetch:
                self.assertEqual(nav.download(output), output)
                self.assertEqual(fetch.call_count, 2)
                self.assertEqual(fetch.call_args_list[0].args, (nav.TILEJSON, nav.JSON_LIMIT))
                self.assertEqual(output.read_bytes(), b"raw-mvt")
            with patch.object(nav, "fetch", side_effect=AssertionError("network")):
                self.assertEqual(nav.download(output), output)
            output.write_bytes(b"")
            with self.assertRaises(ValueError):
                nav.download(output)

    def test_request_identity_and_bounded_read(self):
        response = io.BytesIO(gzip.compress(b"tile"))
        response.geturl = lambda: nav.TILEJSON
        response.headers = {}
        with patch.object(nav.urllib.request, "build_opener") as opener:
            opener.return_value.open.return_value = response
            self.assertEqual(nav.fetch(nav.TILEJSON, 100), b"tile")
            request = opener.return_value.open.call_args.args[0]
            self.assertEqual(request.get_header("User-agent"), nav.USER_AGENT)


if __name__ == "__main__":
    unittest.main()
