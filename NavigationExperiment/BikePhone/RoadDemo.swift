#if NAV6
import CoreGraphics
import Foundation
import NavGeometry
import NavManeuvers
import NavPlanning
import SwiftUI

/// Local artwork only. The fixture and renderer never request location or network access.
struct RoadDemo: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var image: DemoImage?
    @State private var distance = 0.0
    @State private var length = 1.0
    @State private var playing = false
    @State private var daylight = false
    @State private var failed = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    VStack(alignment: .leading, spacing: 6) {
                        Label("Harbor District", systemImage: "map")
                            .font(.title2.bold())
                        Text("Fictional streets and simulated movement. Everything runs offline.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }

                    Group {
                        if let image {
                            Image(decorative: image.value, scale: 1)
                                .resizable()
                                .scaledToFit()
                                .accessibilityLabel("Simulated navigation dashboard")
                        } else {
                            ZStack {
                                Color.black
                                if failed {
                                    Text("The preview could not be rendered.")
                                        .font(.footnote)
                                        .foregroundStyle(.white)
                                } else {
                                    ProgressView().tint(.white)
                                }
                            }
                            .aspectRatio(2, contentMode: .fit)
                        }
                    }
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14)
                            .strokeBorder(.white.opacity(0.15), lineWidth: 1)
                    }

                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("Route distance").font(.headline)
                            Spacer()
                            Text("\(Int((distance * 3.28084).rounded())) / \(Int((length * 3.28084).rounded())) ft")
                                .monospacedDigit()
                                .foregroundStyle(.secondary)
                        }
                        Slider(value: $distance, in: 0...length, onEditingChanged: { editing in
                            if editing { playing = false }
                        })
                            .accessibilityLabel("Route distance")
                            .accessibilityValue("\(Int((distance * 3.28084).rounded())) feet")
                            .disabled(failed || image == nil)
                        HStack {
                            Button {
                                if distance >= length { distance = 0 }
                                playing.toggle()
                            } label: {
                                Label(playing ? "Pause" : "Play", systemImage: playing ? "pause.fill" : "play.fill")
                            }
                            .buttonStyle(.borderedProminent)
                            .disabled(failed || image == nil)
                            Spacer()
                            Button {
                                playing = false
                                distance = 0
                            } label: {
                                Label("Restart", systemImage: "arrow.counterclockwise")
                            }
                            .buttonStyle(.bordered)
                            .disabled(failed || image == nil)
                        }
                    }
                    Toggle("Daylight artwork", isOn: $daylight)
                        .disabled(failed)
                    Text("Scrub to 920 ft for the curve, or around 2,000 ft and 2,590 ft for the turns.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .frame(maxWidth: 850)
                .frame(maxWidth: .infinity)
            }
            .background(Color(red: 0.04, green: 0.07, blue: 0.09))
            .navigationTitle("Road preview")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .preferredColorScheme(.dark)
        .task { await runPreview() }
        .onDisappear { playing = false }
    }

    @MainActor
    private func runPreview() async {
        do {
            let renderer = try await Task.detached(priority: .userInitiated) {
                try DemoRenderer()
            }.value
            guard !Task.isCancelled else { return }
            length = renderer.length
            var previousDistance = -1.0
            var previousDaylight: Bool?
            var last = Date()
            // One render in flight at a time. Pause the clock while rendering falls behind.
            while !Task.isCancelled {
                let now = Date()
                let elapsed = min(0.15, max(0, now.timeIntervalSince(last)))
                last = now
                if playing {
                    distance = min(length, distance + elapsed * 24)
                    if distance >= length { playing = false }
                }
                let requestedDistance = distance
                let requestedDaylight = daylight
                if requestedDistance != previousDistance || requestedDaylight != previousDaylight {
                    let rendered = try await renderer.render(distance: requestedDistance, daylight: requestedDaylight)
                    guard !Task.isCancelled else { return }
                    image = rendered
                    previousDistance = requestedDistance
                    previousDaylight = requestedDaylight
                }
                try await Task.sleep(nanoseconds: !playing ? (reduceMotion ? 250_000_000 : 150_000_000) : 66_000_000)
            }
        } catch is CancellationError {
            return
        } catch {
            failed = true
            playing = false
        }
    }
}

private struct DemoImage: @unchecked Sendable {
    let value: CGImage
}

/// Owns the mutable navigation filters and performs drawing away from the UI.
private actor DemoRenderer {
    nonisolated let length: Double
    private let route: RouteModel
    private let geometry: RouteGeometry
    private let map: RoadMap
    private var session: GeometrySession
    private var previous: Double?

    init() throws {
        let route = try Fixture.route()
        let geometry = try RouteGeometry(route: route)
        let map = try RoadMap(geoJSON: Fixture.geoJSON())
        self.route = route
        self.geometry = geometry
        self.map = map
        self.length = geometry.length
        session = try GeometrySession(route: route, roadMap: map)
    }

    func render(distance: Double, daylight: Bool) throws -> DemoImage {
        // Seeking can move backwards or jump beyond the tracker's continuity window.
        if let previous, distance < previous || distance - previous > 20 {
            session = try GeometrySession(route: route, roadMap: map)
        }
        let now = Date()
        let fix = RideFix(coordinate: geometry.coordinate(at: distance), timestamp: now, accuracy: 3, speed: 9)
        session.receive(fix, course: geometry.bearing(at: distance), now: now)
        let frame = session.frame(at: now)
        let image = try GeometryRenderer().render(frame, theme: daylight ? .daylight : .dark, units: .imperial)
        previous = distance
        return DemoImage(value: image)
    }
}
#endif
