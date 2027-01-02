import Foundation
@testable import NavGeometry
import XCTest

final class OpenFreeMapProviderTests: XCTestCase {
    func testOnlyVersionedOpenFreeMapTemplatesAreAccepted() throws {
        let root = "https://tiles.openfreemap.org/planet/"
        let suffix = "/{z}/{x}/{y}.pbf"
        let valid = root + "20261227_080001_pt" + suffix
        func read(_ url: String, scheme: String = "xyz") throws -> String {
            let data = try JSONSerialization.data(withJSONObject: ["tiles": [url], "scheme": scheme])
            return try OpenFreeMapProvider.readTemplate(data)
        }
        XCTAssertEqual(try read(valid), valid)
        XCTAssertThrowsError(try read(valid, scheme: "tms"))
        for invalid in [valid + "?data=1", root + "../secret" + suffix, root + "foo%2Fbar" + suffix,
                        valid.replacingOccurrences(of: "https:", with: "http:"),
                        valid.replacingOccurrences(of: ".org/", with: ".org.example/")] {
            XCTAssertThrowsError(try read(invalid))
        }
    }

    func testRawAndGzipAreBoundedAndValidated() throws {
        let plain = Data("example".utf8)
        let gzip = Data([31, 139, 8, 0, 0, 0, 0, 0, 2, 255, 75, 173, 72, 204, 45, 200, 73, 5, 0, 159, 155, 236, 110, 7, 0, 0, 0])
        XCTAssertEqual(try OpenFreeMapProvider.unpack(plain), plain)
        XCTAssertEqual(try OpenFreeMapProvider.unpack(gzip), plain)
        XCTAssertThrowsError(try OpenFreeMapProvider.unpack(gzip.dropLast()))
        XCTAssertThrowsError(try OpenFreeMapProvider.unpack(gzip + gzip))
        XCTAssertThrowsError(try OpenFreeMapProvider.unpack(Data()))
        XCTAssertThrowsError(try OpenFreeMapProvider.unpack(Data(count: 4 * 1024 * 1024 + 1)))
    }
}
