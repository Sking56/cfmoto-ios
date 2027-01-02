import Foundation

/// Decodes the road and area subset of an uncompressed OpenMapTiles MVT.
public enum VectorDecoder {
    private enum DecodeError: Error {
        case invalid, limit
    }

    private static let maxInput = 8 * 1024 * 1024
    private static let maxOutput = 4 * 1024 * 1024
    private static let maxFeatures = 10_000
    private static let maxPositions = 50_000
    private static let maxItems = 200_000
    private static let maxString = 4_096

    private final class Budget {
        var fields = 0
        var features = 0
        var positions = 0
        var packedItems = 0
    }

    private enum Value {
        case integer(UInt64)
        case bytes(Range<Int>)
        case fixed
    }

    /// All readers share the original byte storage and a tile-wide budget.
    private struct Reader {
        let data: [UInt8]
        let end: Int
        let budget: Budget
        var index: Int

        init(_ data: [UInt8], _ range: Range<Int>, _ budget: Budget) {
            self.data = data
            index = range.lowerBound
            end = range.upperBound
            self.budget = budget
        }

        mutating func integer() throws -> UInt64 {
            var value: UInt64 = 0
            for shift in stride(from: 0, through: 63, by: 7) {
                guard index < end else { throw DecodeError.invalid }
                let byte = data[index]
                index += 1
                if shift == 63 && byte > 1 { throw DecodeError.invalid }
                value |= UInt64(byte & 127) << shift
                if byte & 128 == 0 { return value }
            }
            throw DecodeError.invalid
        }

        mutating func take(_ count: UInt64) throws -> Range<Int> {
            guard count <= UInt64(end - index) else { throw DecodeError.invalid }
            let start = index
            index += Int(count)
            return start..<index
        }

        mutating func field() throws -> (Int, Value)? {
            if index == end { return nil }
            budget.fields += 1
            guard budget.fields <= VectorDecoder.maxItems else { throw DecodeError.limit }
            let tag = try integer()
            let number = tag >> 3
            guard number > 0, number < 1 << 29 else { throw DecodeError.invalid }
            let value: Value
            switch tag & 7 {
            case 0: value = .integer(try integer())
            case 1: _ = try take(8); value = .fixed
            case 2:
                let length = try integer()
                value = .bytes(try take(length))
            case 5: _ = try take(4); value = .fixed
            default: throw DecodeError.invalid
            }
            return (Int(number), value)
        }

        func string(_ range: Range<Int>) throws -> String {
            guard range.count <= VectorDecoder.maxString else { throw DecodeError.limit }
            guard let value = String(bytes: data[range], encoding: .utf8) else { throw DecodeError.invalid }
            return value
        }

        func packed(_ range: Range<Int>) throws -> [UInt64] {
            var reader = Reader(data, range, budget)
            var result: [UInt64] = []
            while reader.index < reader.end {
                budget.packedItems += 1
                guard budget.packedItems <= VectorDecoder.maxItems else { throw DecodeError.limit }
                let value = try reader.integer()
                guard value <= UInt64(UInt32.max) else { throw DecodeError.invalid }
                result.append(value)
            }
            return result
        }
    }

    private struct Layer {
        var name = ""
        var extent = 4096
        var keys: [String] = []
        var values: [String?] = []
        var features: [Range<Int>] = []
    }

    private struct Feature {
        var kind: UInt64 = 0
        var properties: [String: String] = [:]
        var commands: [UInt64] = []
    }

    private struct Pixel: Equatable {
        let x: Int
        let y: Int
    }

    private struct Vertex: Hashable, Comparable {
        let x: Int
        let y: Int
        let extent: Int

        init(_ p: Pixel, _ extent: Int) {
            func gcd(_ a: Int, _ b: Int) -> Int {
                var x = abs(a), y = abs(b)
                while y != 0 { (x, y) = (y, x % y) }
                return x
            }
            let divisor = gcd(gcd(p.x, p.y), extent)
            x = p.x / divisor
            y = p.y / divisor
            self.extent = extent / divisor
        }

        static func < (a: Self, b: Self) -> Bool {
            if a.x != b.x { return a.x < b.x }
            if a.y != b.y { return a.y < b.y }
            return a.extent < b.extent
        }
    }

    private struct Edge: Hashable {
        let a: Vertex
        let b: Vertex
        init(_ p: Pixel, _ q: Pixel, _ extent: Int) {
            let first = Vertex(p, extent), second = Vertex(q, extent)
            a = min(first, second)
            b = max(first, second)
        }
    }

    private static func layer(_ range: Range<Int>, data: [UInt8], budget: Budget) throws -> Layer {
        var reader = Reader(data, range, budget)
        var layer = Layer()
        while let (number, value) = try reader.field() {
            switch (number, value) {
            case (1, .bytes(let r)): layer.name = try reader.string(r)
            case (2, .bytes(let r)):
                budget.features += 1
                guard budget.features <= maxFeatures else { throw DecodeError.limit }
                layer.features.append(r)
            case (3, .bytes(let r)): layer.keys.append(try reader.string(r))
            case (4, .bytes(let r)):
                var valueReader = Reader(data, r, budget)
                var text: String?
                while let (field, value) = try valueReader.field() {
                    if field == 1, case .bytes(let s) = value { text = try valueReader.string(s) }
                }
                layer.values.append(text)
            case (5, .integer(let n)):
                guard (1...65_536).contains(n) else { throw DecodeError.invalid }
                layer.extent = Int(n)
            default: break
            }
        }
        return layer
    }

    private static func feature(_ range: Range<Int>, layer: Layer, data: [UInt8], budget: Budget) throws -> Feature {
        var reader = Reader(data, range, budget)
        var result = Feature()
        var tags: [UInt64] = []
        while let (number, value) = try reader.field() {
            switch (number, value) {
            case (2, .bytes(let r)): tags += try reader.packed(r)
            case (3, .integer(let kind)): result.kind = kind
            case (4, .bytes(let r)): result.commands += try reader.packed(r)
            default: break
            }
        }
        guard tags.count.isMultiple(of: 2) else { throw DecodeError.invalid }
        for i in stride(from: 0, to: tags.count, by: 2) {
            guard tags[i] < UInt64(layer.keys.count), tags[i + 1] < UInt64(layer.values.count) else {
                throw DecodeError.invalid
            }
            if let text = layer.values[Int(tags[i + 1])] {
                result.properties[layer.keys[Int(tags[i])]] = text
            }
        }
        return result
    }

    /// MVT geometry cursor persists across paths. Polygon rings require ClosePath.
    private static func paths(_ commands: [UInt64], polygon: Bool, extent: Int,
                              budget: Budget) throws -> [[Pixel]] {
        guard !commands.isEmpty else { throw DecodeError.invalid }
        var x = 0, y = 0, i = 0
        var paths: [[Pixel]] = []
        var current: [Pixel] = []
        func delta(_ value: UInt64) -> Int {
            Int(value >> 1) ^ -Int(value & 1)
        }
        func finish() throws {
            guard current.count >= (polygon ? 3 : 2) else { throw DecodeError.invalid }
            paths.append(current)
            current = []
        }
        while i < commands.count {
            let command = commands[i]
            i += 1
            let op = command & 7
            let count = Int(command >> 3)
            guard count > 0 else { throw DecodeError.invalid }
            if op == 7 {
                guard polygon, count == 1 else { throw DecodeError.invalid }
                try finish()
                continue
            }
            guard op == 1 || op == 2, count <= maxPositions - budget.positions,
                  count <= (commands.count - i) / 2 else { throw DecodeError.invalid }
            if op == 1 {
                guard count == 1 else { throw DecodeError.invalid }
                if !current.isEmpty {
                    guard !polygon else { throw DecodeError.invalid }
                    try finish()
                }
            } else if current.isEmpty { throw DecodeError.invalid }
            budget.positions += count
            for _ in 0..<count {
                x += delta(commands[i])
                y += delta(commands[i + 1])
                i += 2
                guard (-extent...2 * extent).contains(x), (-extent...2 * extent).contains(y) else {
                    throw DecodeError.invalid
                }
                current.append(Pixel(x: x, y: y))
            }
        }
        if !current.isEmpty {
            guard !polygon else { throw DecodeError.invalid }
            try finish()
        }
        return paths
    }

    private static func coordinate(_ p: Pixel, extent: Int, tile: VectorTile) -> [Double] {
        let n = 16_384.0
        let x = min(n, max(0, Double(tile.x) + Double(p.x) / Double(extent)))
        let y = min(n, max(0, Double(tile.y) + Double(p.y) / Double(extent)))
        return [x / n * 360 - 180, atan(sinh(.pi * (1 - 2 * y / n))) * 180 / .pi]
    }

    private static func roadClass(_ text: String) -> String {
        switch text {
        case "motorway", "trunk", "primary", "secondary", "motorway_link", "trunk_link",
             "primary_link", "secondary_link": return "major"
        case "minor", "service", "track", "path", "pedestrian", "footway", "steps", "cycleway": return "minor"
        default: return "local"
        }
    }

    private static func name(_ properties: [String: String]) -> String? {
        for key in ["name", "name:latin", "ref"] {
            if let value = properties[key]?.trimmingCharacters(in: .whitespacesAndNewlines),
               !value.isEmpty, value.utf8.count <= 128 { return value }
        }
        return nil
    }

    private static func areaClass(layer: String, properties: [String: String]) -> String? {
        switch layer {
        case "building": return "building"
        case "water": return "water"
        case "park": return "park"
        case "landuse", "landcover":
            let green = ["park", "recreation_ground", "grass", "grassland", "forest", "wood"]
            if green.contains(properties["class"] ?? "") || green.contains(properties["subclass"] ?? "") {
                return "park"
            }
            return nil
        default: return nil
        }
    }

    /// Accepts a raw (already decompressed) z14 tile. Unknown layers are ignored.
    public static func geoJSON(_ data: Data, tile: VectorTile) throws -> Data {
        guard data.count <= maxInput else { throw DecodeError.limit }
        guard (0..<16_384).contains(tile.x), (0..<16_384).contains(tile.y) else { throw DecodeError.invalid }
        let bytes = Array(data)
        let budget = Budget()
        var reader = Reader(bytes, 0..<bytes.count, budget)
        var layers: [Layer] = []
        while let (number, value) = try reader.field() {
            if number == 3, case .bytes(let r) = value {
                layers.append(try layer(r, data: bytes, budget: budget))
            }
        }
        var names: [Edge: Set<String>] = [:]
        for layer in layers where layer.name == "transportation_name" {
            for raw in layer.features {
                let f = try feature(raw, layer: layer, data: bytes, budget: budget)
                guard f.kind == 2, let label = name(f.properties) else { continue }
                for path in try paths(f.commands, polygon: false, extent: layer.extent, budget: budget) {
                    for (a, b) in zip(path, path.dropFirst()) where a != b {
                        names[Edge(a, b, layer.extent), default: []].insert(label)
                    }
                }
            }
        }
        var output: [[String: Any]] = []
        func append(_ geometry: [String: Any], kind: String, label: String?) throws {
            guard output.count < maxFeatures else { throw DecodeError.limit }
            var props = ["class": kind]
            if let label { props["name"] = label }
            output.append(["type": "Feature", "properties": props, "geometry": geometry])
        }
        for layer in layers {
            let road = layer.name == "transportation"
            guard road || ["building", "water", "park", "landuse", "landcover"].contains(layer.name) else { continue }
            for raw in layer.features {
                let f = try feature(raw, layer: layer, data: bytes, budget: budget)
                if road {
                    guard f.kind == 2, !["rail", "transit", "aerialway", "ferry"].contains(f.properties["class"] ?? "") else { continue }
                    for path in try paths(f.commands, polygon: false, extent: layer.extent, budget: budget) {
                        guard path.contains(where: { $0 != path[0] }) else { continue }
                        var label = name(f.properties)
                        if label == nil {
                            var matches = Set<String>()
                            for (a, b) in zip(path, path.dropFirst()) where a != b {
                                if let candidates = names[Edge(a, b, layer.extent)] {
                                    // Two different names already establish ambiguity.
                                    for candidate in candidates {
                                        matches.insert(candidate)
                                        if matches.count > 1 { break }
                                    }
                                }
                                if matches.count > 1 { break }
                            }
                            if matches.count == 1 { label = matches.first }
                        }
                        let coords = path.map { coordinate($0, extent: layer.extent, tile: tile) }
                        try append(["type": "LineString", "coordinates": coords],
                                   kind: roadClass(f.properties["class"] ?? ""), label: label)
                    }
                } else if f.kind == 3, let kind = areaClass(layer: layer.name, properties: f.properties) {
                    let rings = try paths(f.commands, polygon: true, extent: layer.extent, budget: budget)
                    var polygon: [[[Double]]] = []
                    func emit() throws {
                        if !polygon.isEmpty {
                            try append(["type": "Polygon", "coordinates": polygon], kind: kind, label: name(f.properties))
                            polygon = []
                        }
                    }
                    for ring in rings {
                        var area = 0
                        for (a, b) in zip(ring, Array(ring.dropFirst()) + [ring[0]]) {
                            area += a.x * b.y - b.x * a.y
                        }
                        guard area != 0 else { throw DecodeError.invalid }
                        // Positive screen-space area denotes an exterior in MVT.
                        if area > 0 { try emit() }
                        else if polygon.isEmpty { throw DecodeError.invalid }
                        var coords = ring.reversed().map { coordinate($0, extent: layer.extent, tile: tile) }
                        if coords.first != coords.last, let first = coords.first { coords.append(first) }
                        polygon.append(coords)
                    }
                    try emit()
                }
            }
        }
        let result = try JSONSerialization.data(withJSONObject: ["type": "FeatureCollection", "features": output])
        guard result.count <= maxOutput else { throw DecodeError.limit }
        return result
    }
}
