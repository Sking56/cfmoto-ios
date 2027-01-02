import XCTest
import NavPlanning
@testable import NavManeuvers

final class ManeuverClassifierTests: XCTestCase {
    private func classify(_ instruction: String) throws -> Maneuver {
        let coordinate = try RouteCoordinate(latitude: 0, longitude: 0)
        let step = try RouteStep(instruction: instruction, notice: nil, distance: 10, coordinates: [coordinate])
        return ManeuverClassifier.classify(step)
    }

    func testTurnsAndStrength() throws {
        let cases: [(String, TurnKind)] = [
            ("Turn left onto Main Street", .left),
            ("Turn right onto Broadway", .right),
            ("Slight right onto Oak Road", .slightRight),
            ("Keep left at the fork", .slightLeft),
            ("Turn sharply left onto Hill Road", .sharpLeft),
            ("Turn sharp right onto Hill Road", .sharpRight),
            ("Make a U-turn onto Main Street", .uTurn),
            ("Continue straight on Main Street", .straight)
        ]
        for (text, kind) in cases {
            XCTAssertEqual(try classify(text).kind, kind, text)
        }
    }

    func testExitsRoundaboutsAndArrival() throws {
        let cases: [(String, TurnKind)] = [
            ("Take the exit on the right toward Airport", .exitRight),
            ("Take the exit left onto Lake Road", .exitLeft),
            ("Take the left exit onto Lake Road", .exitLeft),
            ("Take the exit right onto Lake Road", .exitRight),
            ("Take the right exit onto Lake Road", .exitRight),
            ("Take the left ramp onto Highway 1", .exitLeft),
            ("Take the ramp on the left", .exitLeft),
            ("At the roundabout, take the second exit", .roundabout),
            ("Take the second exit at the roundabout", .roundabout),
            ("You have arrived at your destination", .arrive),
            ("Arrive at Summit", .arrive),
            ("Destination will be on the right", .arrive)
        ]
        for (text, kind) in cases {
            XCTAssertEqual(try classify(text).kind, kind, text)
        }
    }

    func testRoundaboutPreservesExitInformation() throws {
        let instruction = "At the roundabout, take the third exit onto Lake Road"
        let maneuver = try classify(instruction)
        XCTAssertEqual(maneuver.kind, .roundabout)
        XCTAssertEqual(maneuver.instruction, instruction)
    }

    func testRoadAndUnknownInstructions() throws {
        let turn = try classify("Turn right onto North Main Street")
        XCTAssertEqual(turn.road, "North Main Street")
        XCTAssertEqual(turn.instruction, "Turn right onto North Main Street")
        for text in ["Tournez à gauche", "Follow Left Bank Road", "Take the exit", ""] {
            let maneuver = try classify(text)
            XCTAssertEqual(maneuver.kind, .unknown)
            XCTAssertNil(maneuver.road)
            XCTAssertEqual(maneuver.instruction, text)
        }
    }
}
