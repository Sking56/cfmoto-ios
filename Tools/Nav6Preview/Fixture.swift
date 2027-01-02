import Foundation
import NavPlanning

/// Fictional Harbor District. All geometry uses the same local meter grid.
enum Fixture {
    private struct Point: Equatable {
        let x: Double
        let y: Double

        init(_ x: Double, _ y: Double) {
            self.x = x
            self.y = y
        }

        var lonLat: [Double] {
            let degreesPerMeter = 180 / (Double.pi * 6_371_000)
            return [x * degreesPerMeter, y * degreesPerMeter]
        }

        func coordinate() throws -> RouteCoordinate {
            try RouteCoordinate(latitude: lonLat[1], longitude: lonLat[0])
        }
    }

    private struct Road {
        let name: String
        let kind: String
        let points: [Point]

        init(_ name: String, _ kind: String, _ points: [Point]) {
            self.name = name
            self.kind = kind
            self.points = points
        }
    }

    private static var routeRoads: [Road] {
        // A quarter circle connects the northbound lane to eastbound Meridian.
        let bend = (0...12).map { index -> Point in
            let angle = Double.pi - Double(index) * Double.pi / 24
            return Point(55 + 55 * cos(angle), 240 + 55 * sin(angle))
        }
        // Use exact endpoints at street junctions.
        let curve = [Point(0, 240)] + Array(bend.dropFirst().dropLast()) + [Point(55, 295)]
        return [
            Road("Alder Lane", "local", [Point(0, 0), Point(0, 80), Point(0, 160), Point(0, 240)]),
            Road("Meridian Avenue", "major", curve + [Point(150, 295), Point(245, 295), Point(340, 295)]),
            Road("Juniper Street", "local", [Point(340, 295), Point(340, 355), Point(340, 415), Point(340, 475)]),
            Road("Lantern Row", "local", [Point(340, 475), Point(270, 475), Point(200, 475), Point(130, 475)])
        ]
    }

    private static var network: [Road] {
        var roads = routeRoads
        roads += [
            Road("Alder Lane", "local", [Point(0, -350), Point(0, -210), Point(0, -100), Point(0, 0)]),
            Road("Alder Lane", "local", [Point(55, 295), Point(55, 365), Point(55, 420), Point(55, 475), Point(55, 570)]),
            Road("Meridian Avenue", "major", [Point(340, 295), Point(450, 295), Point(570, 295), Point(700, 295), Point(850, 295)]),
            Road("Juniper Street", "local", [Point(340, 475), Point(340, 550), Point(340, 650), Point(340, 780)]),
            Road("Juniper Street", "local", [Point(340, 295), Point(340, 240), Point(340, 160), Point(340, 80), Point(340, 0), Point(340, -150), Point(340, -350)]),
            Road("Lantern Row", "local", [Point(-440, 475), Point(-320, 475), Point(-210, 475), Point(-100, 475), Point(0, 475), Point(55, 475), Point(130, 475)]),
            Road("Lantern Row", "local", [Point(340, 475), Point(450, 475), Point(570, 475), Point(700, 475), Point(850, 475)]),
            Road("Mill Road", "major", [Point(-440, 160), Point(-320, 160), Point(-210, 160), Point(-100, 160), Point(0, 160), Point(110, 160), Point(225, 160), Point(340, 160), Point(450, 160), Point(570, 160), Point(700, 160), Point(850, 160)]),
            Road("Copper Street", "local", [Point(-440, 0), Point(-320, 0), Point(-210, 0), Point(-100, 0), Point(0, 0), Point(110, 0), Point(225, 0), Point(340, 0), Point(450, 0), Point(570, 0), Point(700, 0), Point(850, 0)]),
            Road("Orchard Walk", "minor", [Point(-210, 160), Point(-155, 235), Point(-100, 305), Point(-45, 390), Point(0, 475)]),
            Road("Mill Cut", "minor", [Point(110, 160), Point(145, 210), Point(150, 295)]),
            Road("Garden Passage", "minor", [Point(150, 295), Point(175, 365), Point(200, 420), Point(200, 475)]),
            Road("Sailmakers Way", "local", [Point(450, 0), Point(450, 80), Point(450, 160), Point(450, 225), Point(450, 295), Point(450, 385), Point(450, 475), Point(450, 570), Point(450, 680)]),
            Road("Foundry Slip", "local", [Point(-320, -350), Point(-320, -210), Point(-320, -100), Point(-320, 0), Point(-320, 80), Point(-320, 160), Point(-320, 245), Point(-320, 340), Point(-320, 475), Point(-320, 570), Point(-320, 680)]),
            Road("West Bank", "local", [Point(-100, -350), Point(-100, -210), Point(-100, -100), Point(-100, 0), Point(-100, 80), Point(-100, 160), Point(-100, 235), Point(-100, 305), Point(-100, 390), Point(-100, 475), Point(-100, 570), Point(-100, 680)]),
            Road("East Quay", "major", [Point(700, -350), Point(700, -210), Point(700, -100), Point(700, 0), Point(700, 80), Point(700, 160), Point(700, 225), Point(700, 295), Point(700, 385), Point(700, 475), Point(700, 570), Point(700, 680), Point(700, 780)])
        ]
        // Secondary blocks extend the district beyond the navigation corridor.
        let columns: [(Double, String)] = [(-440, "Willow Street"), (-210, "Potter Street"),
                                            (110, "Cedar Street"), (225, "Market Street"),
                                            (570, "Beacon Street"), (850, "Harbor Street")]
        for (x, name) in columns {
            if x < 0 || x > 340 {
                let ys: [Double] = [-350, -210, -100, 0, 80, 160]
                roads.append(Road(name, "local", ys.map { Point(x, $0) }))
                let upper: [Double] = [475, 570, 680, 780]
                roads.append(Road(name, "local", upper.map { Point(x, $0) }))
            } else {
                roads.append(Road(name, "local", [-350.0, -210, -100, 0, 80, 160].map { Point(x, $0) }))
            }
        }
        let rows: [(Double, String)] = [(-350, "South Terrace"), (-210, "Brickworks Road"),
                                         (-100, "Copper Court"), (570, "North Terrace"), (680, "Hill Road")]
        for (y, name) in rows {
            let xs: [Double] = [-440, -320, -210, -100, 0, 110, 225, 340, 450, 570, 700, 850]
            roads.append(Road(name, "local", xs.map { Point($0, y) }))
        }
        roads += [
            Road("Kiln Alley", "minor", [Point(-320, 80), Point(-210, 80), Point(-100, 80), Point(0, 80), Point(110, 80), Point(225, 80), Point(340, 80)]),
            Road("Cask Alley", "minor", [Point(450, 80), Point(570, 80), Point(700, 80), Point(850, 80)]),
            Road("Museum Walk", "minor", [Point(340, 355), Point(390, 385), Point(450, 385)]),
            Road("Beacon Steps", "minor", [Point(450, 385), Point(510, 430), Point(570, 475)]),
            Road("Quarry Bend", "local", [Point(-320, 245), Point(-275, 270), Point(-210, 305), Point(-150, 320), Point(-100, 305)]),
            Road("Potter Lane", "local", [Point(-440, 295), Point(-380, 295), Point(-320, 295), Point(-260, 295), Point(-210, 305)]),
            Road("Glasshouse Walk", "minor", [Point(55, 365), Point(105, 365), Point(175, 365)]),
            Road("Dockside Cut", "minor", [Point(570, 160), Point(610, 220), Point(670, 270), Point(700, 295)]),
            Road("Signal Lane", "local", [Point(570, 295), Point(570, 385), Point(570, 475)]),
            Road("North Link", "minor", [Point(130, 475), Point(130, 525), Point(110, 570)])
        ]
        return roads
    }

    private static func meters(_ a: Point, _ b: Point) -> Double {
        // Haversine, using the same Earth radius as RouteGeometry.
        let r = 6_371_000.0
        let lat1 = a.y / r
        let lat2 = b.y / r
        let h = pow(sin((lat2 - lat1) / 2), 2)
            + cos(lat1) * cos(lat2) * pow(sin((b.x - a.x) / (2 * r)), 2)
        return 2 * r * asin(sqrt(min(1, max(0, h))))
    }

    static func route() throws -> RouteModel {
        let roads = routeRoads
        let instructions = [
            "Head north on Alder Lane",
            "Bear right onto Meridian Avenue",
            "Turn left onto Juniper Street",
            "Turn left onto Lantern Row"
        ]
        var points: [Point] = []
        var steps: [RouteStep] = []
        var total = 0.0
        for (road, instruction) in zip(roads, instructions) {
            let length = zip(road.points, road.points.dropFirst()).reduce(0.0) {
                $0 + meters($1.0, $1.1)
            }
            let coordinates = try road.points.map { try $0.coordinate() }
            steps.append(try RouteStep(instruction: instruction, notice: nil,
                                       distance: length, coordinates: coordinates))
            total += length
            points.append(contentsOf: points.isEmpty ? road.points : Array(road.points.dropFirst()))
        }
        guard let last = points.last else { throw PlanningError.invalidInput }
        steps.append(try RouteStep(instruction: "Arrive at Lantern Square", notice: nil,
                                   distance: 0, coordinates: [try last.coordinate()]))
        return try RouteModel(name: "Harbor District", coordinates: points.map { try $0.coordinate() },
                              steps: steps, totalDistance: total, expectedTravelTime: total / 9)
    }

    static func geoJSON() throws -> Data {
        let features: [[String: Any]] = network.map { road in
            ["type": "Feature",
             "properties": ["name": road.name, "class": road.kind],
             "geometry": ["type": "LineString", "coordinates": road.points.map(\.lonLat)]]
        }
        return try JSONSerialization.data(withJSONObject: ["type": "FeatureCollection", "features": features],
                                          options: [.sortedKeys])
    }
}
