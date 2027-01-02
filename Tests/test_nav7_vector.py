"""Synthetic, offline MVT tests."""
import json
import math
from pathlib import Path
import sys
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "Tools"))
import Nav7Vector as nav


def varint(value):
    out = bytearray()
    while value >= 128:
        out.append((value & 127) | 128)
        value >>= 7
    out.append(value)
    return bytes(out)


def field(number, value):
    if isinstance(value, int):
        return varint(number << 3) + varint(value)
    return varint(number << 3 | 2) + varint(len(value)) + value


def zz(value):
    return value * 2 if value >= 0 else -value * 2 - 1


def geometry(paths):
    values = []
    x = y = 0
    for path in paths:
        values.append(9)
        nx, ny = path[0]
        values.extend((zz(nx - x), zz(ny - y)))
        x, y = nx, ny
        values.append((len(path) - 1) << 3 | 2)
        for nx, ny in path[1:]:
            values.extend((zz(nx - x), zz(ny - y)))
            x, y = nx, ny
    return b"".join(map(varint, values))


def layer(name, features, extent=4096):
    keys = ["class", "name"]
    values = []
    encoded = []
    for ident, kind, props, commands in features:
        tags = []
        for key, value in props.items():
            keys_index = keys.index(key)
            if value not in values:
                values.append(value)
            tags.extend((keys_index, values.index(value)))
        feature = field(1, ident) + field(2, b"".join(map(varint, tags)))
        feature += field(3, kind) + field(4, commands)
        encoded.append(field(2, feature))
    data = field(1, name.encode()) + b"".join(encoded)
    data += b"".join(field(3, key.encode()) for key in keys)
    data += b"".join(field(4, field(1, value.encode())) for value in values)
    return field(3, data + field(5, extent) + field(15, 2))


class VectorTests(unittest.TestCase):
    def test_roads_names_and_counts(self):
        line = geometry([[(0, 0), (2048, 2048), (4096, 4096)]])
        tile = layer("transportation", [
            (12, 2, {"class": "primary"}, line),
            (13, 2, {"class": "service", "name": "Mill Alley"}, line),
            (14, 2, {"class": "residential", "name": "Oak Lane"}, line),
        ])
        tile += layer("transportation_name", [(12, 2, {"name": "Harbor Road"}, line)])
        for name in ("building", "water", "park"):
            tile += layer(name, [(1, 3, {}, b"")])
        output, counts = nav.convert(tile)
        features = json.loads(output)["features"]
        self.assertEqual(counts, dict(roads=3, building=1, water=1, park=1))
        self.assertEqual([f["properties"] for f in features], [
            dict(name="Harbor Road", **{"class": "major"}),
            dict(name="Mill Alley", **{"class": "minor"}),
            dict(name="Oak Lane", **{"class": "local"}),
        ])
        coords = features[0]["geometry"]["coordinates"]
        self.assertEqual(features[0]["geometry"]["type"], "LineString")
        self.assertAlmostEqual(coords[0][0], 2621 / 16384 * 360 - 180)
        self.assertAlmostEqual(coords[1][1], math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * 6332.5 / 16384)))))
        self.assertTrue(all(-180 <= lon <= 180 and -90 <= lat <= 90 for lon, lat in coords))

    def test_multiline_and_shared_segment_name(self):
        paths = [[(10, 20), (30, 40)], [(100, 200), (90, 190)]]
        tile = layer("transportation", [(1, 2, {"class": "minor"}, geometry(paths))])
        tile += layer("transportation_name", [(2, 2, {"name": "Cedar"}, geometry(paths))])
        output, counts = nav.convert(tile)
        self.assertEqual(counts["roads"], 2)
        self.assertEqual([f["properties"]["name"] for f in json.loads(output)["features"]], ["Cedar", "Cedar"])

    def test_ignores_rail_and_single_vertex_name_crossings(self):
        road = geometry([[(10, 10), (50, 50)]])
        crossing = geometry([[(50, 50), (90, 10)]])
        tile = layer("transportation", [(1, 2, {"class": "minor"}, road),
                                        (2, 2, {"class": "rail"}, crossing)])
        tile += layer("transportation_name", [(3, 2, {"name": "Cross Road"}, crossing)])
        output, counts = nav.convert(tile)
        self.assertEqual(counts["roads"], 1)
        self.assertEqual(json.loads(output)["features"][0]["properties"]["name"], "")

    def test_intersection_and_matching_id_do_not_supply_names(self):
        road = geometry([[(10, 50), (50, 50), (90, 50)]])
        crossing = geometry([[(50, 10), (50, 50), (50, 90)]])
        tile = layer("transportation", [(7, 2, {"class": "minor"}, road)])
        tile += layer("transportation_name", [(7, 2, {"name": "Cross Road"}, crossing)])
        output, _ = nav.convert(tile)
        self.assertEqual(json.loads(output)["features"][0]["properties"]["name"], "")

    def test_reversed_segment_and_ambiguous_labels(self):
        road = geometry([[(10, 10), (50, 50), (90, 50)]])
        reverse = geometry([[(50, 50), (10, 10)]])
        other = geometry([[(90, 50), (50, 50)]])
        tile = layer("transportation", [(1, 2, {}, road)])
        names = [(2, 2, {"name": "Cedar"}, reverse)]
        output, _ = nav.convert(tile + layer("transportation_name", names))
        self.assertEqual(json.loads(output)["features"][0]["properties"]["name"], "Cedar")
        names.append((3, 2, {"name": "Birch"}, other))
        output, _ = nav.convert(tile + layer("transportation_name", names))
        self.assertEqual(json.loads(output)["features"][0]["properties"]["name"], "")
        explicit = layer("transportation", [(1, 2, {"name": "Main"}, road)])
        output, _ = nav.convert(explicit + layer("transportation_name", names))
        self.assertEqual(json.loads(output)["features"][0]["properties"]["name"], "Main")

    def test_invalid_inputs_are_bounded(self):
        for data in (b"", b"\x1a\x80", b"\x80" * 11, b"\x0b",
                     layer("transportation", [(1, 2, {}, b"\x0a")]),
                     layer("transportation", [(1, 2, {}, varint(1 << 40))]),
                     layer("transportation", [(1, 2, {}, geometry([[(0, 0), (9000, 0)]]))]),
                     layer("transportation", [(1, 2, {}, b"")], extent=0)):
            with self.subTest(data=data[:12]), self.assertRaises(nav.TileError):
                nav.convert(data)
        with self.assertRaises(nav.TileError):
            nav.convert(b"x" * (nav.MAX_INPUT + 1))
        with self.assertRaises(nav.TileError):
            nav.convert(b"", z=14, x=-1)

    def test_long_names_and_degenerate_lines(self):
        tile = layer("transportation", [(1, 2, {"name": "é" * 100},
                                        geometry([[(1, 1), (1, 1)], [(2, 2), (3, 3)]]))])
        output, counts = nav.convert(tile)
        self.assertEqual(counts["roads"], 1)
        self.assertEqual(json.loads(output)["features"][0]["properties"]["name"], "")


if __name__ == "__main__":
    unittest.main()
