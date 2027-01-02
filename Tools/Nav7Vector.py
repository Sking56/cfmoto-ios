"""Convert one uncompressed OpenMapTiles MVT to a NAV-6 road GeoJSON layer."""
import argparse
import json
import math
from pathlib import Path
import sys

ROOT = Path(__file__).resolve().parents[1]
MAX_INPUT = 8 * 1024 * 1024
MAX_OUTPUT = 4 * 1024 * 1024
MAX_FEATURES = 10_000
MAX_POSITIONS = 50_000
MAX_ITEMS = 200_000
MAX_STRING = 4096


class TileError(ValueError):
    """Invalid or excessively large tile."""


class Reader:
    def __init__(self, data):
        self.data = memoryview(data)
        self.pos = 0
        self.items = 0

    def varint(self):
        value = 0
        for shift in range(0, 70, 7):
            if self.pos >= len(self.data):
                raise TileError("truncated varint")
            byte = self.data[self.pos]
            self.pos += 1
            if shift == 63 and byte > 1:
                raise TileError("varint overflow")
            value |= (byte & 127) << shift
            if not byte & 128:
                return value
        raise TileError("varint overflow")

    def take(self, size):
        if size > len(self.data) - self.pos:
            raise TileError("truncated field")
        start = self.pos
        self.pos += size
        return self.data[start:self.pos]

    def fields(self):
        while self.pos < len(self.data):
            self.items += 1
            if self.items > MAX_ITEMS:
                raise TileError("too many fields")
            tag = self.varint()
            number, wire = tag >> 3, tag & 7
            if not 1 <= number < 2**29:
                raise TileError("invalid field number")
            if wire == 0:
                value = self.varint()
            elif wire == 1:
                value = self.take(8)
            elif wire == 2:
                value = self.take(self.varint())
            elif wire == 5:
                value = self.take(4)
            else:
                raise TileError("unsupported wire type")
            yield number, wire, value


def string(data):
    if len(data) > MAX_STRING:
        raise TileError("string too long")
    try:
        return bytes(data).decode("utf-8")
    except UnicodeDecodeError as error:
        raise TileError("invalid UTF-8") from error


def packed(data):
    reader = Reader(data)
    result = []
    while reader.pos < len(reader.data):
        if len(result) >= MAX_ITEMS:
            raise TileError("packed field too large")
        result.append(reader.varint())
    return result


def value_string(data):
    for number, wire, value in Reader(data).fields():
        if number == 1 and wire == 2:
            return string(value)
    return None


def layer(data):
    name, extent = None, 4096
    keys, values, features = [], [], []
    for number, wire, value in Reader(data).fields():
        if number == 1 and wire == 2:
            name = string(value)
        elif number == 2 and wire == 2:
            features.append(value)
        elif number == 3 and wire == 2:
            keys.append(string(value))
        elif number == 4 and wire == 2:
            values.append(value_string(value))
        elif number == 5 and wire == 0:
            extent = value
        if len(features) > MAX_FEATURES or len(keys) > MAX_ITEMS or len(values) > MAX_ITEMS:
            raise TileError("layer too large")
    if not 1 <= extent <= 65536:
        raise TileError("invalid extent")
    return name, extent, keys, values, features


def feature(data, keys, values):
    ident, kind, tags, geometry = None, 0, [], []
    for number, wire, value in Reader(data).fields():
        if number == 1 and wire == 0:
            ident = value
        elif number == 2 and wire == 2:
            tags.extend(packed(value))
        elif number == 3 and wire == 0:
            kind = value
        elif number == 4 and wire == 2:
            geometry.extend(packed(value))
        if len(tags) > MAX_ITEMS or len(geometry) > MAX_ITEMS:
            raise TileError("feature too large")
    if len(tags) % 2:
        raise TileError("invalid tags")
    props = {}
    for i in range(0, len(tags), 2):
        k, v = tags[i:i + 2]
        if k >= len(keys) or v >= len(values):
            raise TileError("invalid tag index")
        if values[v] is not None:
            props[keys[k]] = values[v]
    return ident, kind, props, geometry


def zigzag(value):
    return (value >> 1) ^ -(value & 1)


def lines(commands, extent, budget):
    x = y = i = 0
    paths = []
    current = None
    while i < len(commands):
        command = commands[i]
        i += 1
        op, count = command & 7, command >> 3
        if op not in (1, 2) or not count or count > budget[0] or i + 2 * count > len(commands):
            raise TileError("invalid line command")
        if op == 1 and count != 1:
            raise TileError("invalid move command")
        if op == 2 and current is None:
            raise TileError("line without move")
        budget[0] -= count
        for _ in range(count):
            x += zigzag(commands[i])
            y += zigzag(commands[i + 1])
            i += 2
            if not -extent <= x <= 2 * extent or not -extent <= y <= 2 * extent:
                raise TileError("coordinate outside tile buffer")
            if op == 1:
                current = []
                paths.append(current)
            current.append((x, y))
    return [path for path in paths if len(path) >= 2 and any(p != path[0] for p in path[1:])]


def lonlat(point, extent, z, tile_x, tile_y):
    n = 2**z
    x = min(float(n), max(0.0, tile_x + point[0] / extent))
    y = min(float(n), max(0.0, tile_y + point[1] / extent))
    return [x / n * 360 - 180, math.degrees(math.atan(math.sinh(math.pi * (1 - 2 * y / n))))]


def road_class(props):
    kind = props.get("class", "")
    if kind in ("motorway", "trunk", "primary", "secondary", "motorway_link", "trunk_link",
                "primary_link", "secondary_link"):
        return "major"
    if kind in ("minor", "service", "track", "path", "pedestrian", "footway", "steps", "cycleway"):
        return "minor"
    return "local"


def road_name(props):
    for key in ("name", "name:latin", "ref"):
        name = props.get(key, "").strip()
        if name and len(name.encode("utf-8")) <= 128:
            return name
    return ""


def segment_keys(path, extent):
    # Reduce tile coordinates as rational pairs so different layer extents
    # compare exactly. Direction does not affect segment identity.
    def normalized(point):
        px, py = point
        divisor = math.gcd(math.gcd(px, py), extent)
        return (px // divisor, py // divisor, extent // divisor)

    points = [normalized(point) for point in path]
    for a, b in zip(points, points[1:]):
        if a != b:
            yield (a, b) if a < b else (b, a)


def convert(data, z=14, x=2621, y=6332):
    if len(data) > MAX_INPUT or not 0 <= z <= 22 or not 0 <= x < 2**z or not 0 <= y < 2**z:
        raise TileError("invalid tile size or coordinates")
    layers = []
    for number, wire, value in Reader(data).fields():
        if number == 3 and wire == 2:
            layers.append(layer(value))
    counts = {"building": 0, "water": 0, "park": 0}
    names_by_segment = {}
    roads = []
    budget = [MAX_POSITIONS]
    total_features = sum(len(item[4]) for item in layers)
    if total_features > MAX_FEATURES:
        raise TileError("too many tile features")
    # Read name lines first. OpenMapTiles may split a road into several features.
    for name, extent, keys, values, features in layers:
        if name != "transportation_name":
            continue
        for raw in features:
            _, kind, props, commands = feature(raw, keys, values)
            label = road_name(props)
            if kind != 2 or not label:
                continue
            paths = lines(commands, extent, budget)
            for path in paths:
                for key in segment_keys(path, extent):
                    names_by_segment.setdefault(key, set()).add(label)
    for name, extent, keys, values, features in layers:
        if name in ("building", "water", "park"):
            counts[name] += len(features)
        if name != "transportation":
            continue
        for raw in features:
            ident, kind, props, commands = feature(raw, keys, values)
            if kind != 2 or props.get("class") in ("rail", "transit", "aerialway", "ferry"):
                continue
            for path in lines(commands, extent, budget):
                label = road_name(props)
                if not label:
                    matches = set()
                    for key in segment_keys(path, extent):
                        matches.update(names_by_segment.get(key, ()))
                    if len(matches) == 1:
                        label = next(iter(matches))
                coordinates = []
                for point in path:
                    position = lonlat(point, extent, z, x, y)
                    if not coordinates or position != coordinates[-1]:
                        coordinates.append(position)
                if len(coordinates) >= 2:
                    roads.append({"type": "Feature", "properties": {"name": label, "class": road_class(props)},
                                  "geometry": {"type": "LineString", "coordinates": coordinates}})
    if not roads or len(roads) > MAX_FEATURES:
        raise TileError("no usable roads or too many lines")
    output = json.dumps({"type": "FeatureCollection", "features": roads}, separators=(",", ":"),
                        ensure_ascii=False, allow_nan=False).encode("utf-8")
    if len(output) > MAX_OUTPUT:
        raise TileError("output too large")
    return output, {"roads": len(roads), **counts}


def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, default=ROOT / "build/Nav7/sample.pbf")
    parser.add_argument("--output", type=Path, default=ROOT / "build/Nav7/sample.geojson")
    parser.add_argument("--z", type=int, default=14)
    parser.add_argument("--x", type=int, default=2621)
    parser.add_argument("--y", type=int, default=6332)
    args = parser.parse_args(argv)
    try:
        with args.input.open("rb") as source:
            data = source.read(MAX_INPUT + 1)
        output, counts = convert(data, args.z, args.x, args.y)
        args.output.parent.mkdir(parents=True, exist_ok=True)
        args.output.write_bytes(output)
    except (OSError, TileError) as error:
        print(f"NAV-7 conversion failed: {error}", file=sys.stderr)
        return 1
    print(json.dumps(counts, sort_keys=True))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
