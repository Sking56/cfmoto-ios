import Foundation
import OpenCFMotoCore
import OpenCFMotoIdentity

guard Array(CommandLine.arguments.dropFirst()) == ["--fixtures"] else {
    print("Usage: IdentityProbe --fixtures (offline invented data only)")
    exit(2)
}

struct Record: Encodable {
    let generation: Int
    let challenge: String
    let wire: Data
}
struct Document: Encodable {
    let result = "GENERATED"
    let profile = "legacy-android-identity-offline"
    let records: [Record]
}

do {
    let challenges = ["SYNTHETIC-HU-0001", " fixture spaces ", "fixture-\"\\", "fixture-\u{00e9}-\u{1f680}",
                      "fixture\0tail", String(repeating: "a", count: 117),
                      String(repeating: "\u{00e9}", count: 58) + "x", "SYNTHETIC-HU-0001"]
    var records: [Record] = []
    for generation in 0..<2 {
        let metadata = try LegacyClientMetadata(phoneBrand: "FixtureBrand", phoneModel: "FixtureModel", phoneOSVersion: "FixtureOS")
        let identity = try LegacyClientIdentity(metadata: metadata)
        let negotiator = Negotiator(identity: identity)
        for challenge in challenges {
            let request = try JSONSerialization.data(withJSONObject: ["HUID": challenge])
            let result = try negotiator.handle(.pxc(PXCFrame(command: 0x10010, body: request)), on: .pxcControl)
            guard result.evidence == [.identity], result.replies.count == 1 else { exit(1) }
            records.append(Record(generation: generation, challenge: challenge, wire: try result.replies[0].encoded()))
        }
    }
    let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
    print(String(decoding: try encoder.encode(Document(records: records)), as: UTF8.self))
} catch {
    print("IdentityProbe failed (offline fixture generation)")
    exit(1)
}
