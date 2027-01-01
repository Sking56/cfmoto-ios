import NavPlanning

/// Fixed fictional examples. Never calculate directions or request location in demo mode.
struct DemoTrip: RouteProviding {
    static let origin = try! RouteCoordinate(latitude: 37.774, longitude: -122.464)
    static let places = [
        try! Destination(name: "Coastal lookout", subtitle: "Sample ride · Pacific coast",
                         coordinate: RouteCoordinate(latitude: 37.779, longitude: -122.51)),
        try! Destination(name: "Marina overlook", subtitle: "Sample ride · Bay shore",
                         coordinate: RouteCoordinate(latitude: 37.805, longitude: -122.441))
    ]

    func routes(from start: RouteCoordinate, to end: Destination) async throws -> [RouteModel] {
        let coast = end == Self.places.first
        let finish = end.coordinate
        return try [false, true].map { scenic in
            let bend = try RouteCoordinate(latitude: scenic ? 37.79 : 37.776,
                                           longitude: coast ? -122.49 : -122.444)
            let distance = (coast ? 4600.0 : 5200.0) + (scenic ? 1800 : 0)
            let steps = try [
                RouteStep(instruction: "Follow the sample route", notice: "Illustration only",
                          distance: distance / 2, coordinates: [start, bend]),
                RouteStep(instruction: scenic ? "Continue past the viewpoint" : "Continue through the park",
                          notice: nil, distance: distance / 2, coordinates: [bend, finish]),
                RouteStep(instruction: "Arrive at the overlook", notice: nil, distance: 0, coordinates: [finish])
            ]
            return try RouteModel(name: scenic ? "Scenic loop" : "Park crossing", coordinates: [start, bend, finish],
                                  steps: steps, totalDistance: distance, expectedTravelTime: scenic ? 960 : 660)
        }
    }
}
