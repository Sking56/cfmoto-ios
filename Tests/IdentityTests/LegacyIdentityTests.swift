import Dispatch
import Foundation
import Security
import XCTest
import OpenCFMotoCore
@testable import OpenCFMotoIdentity

final class LegacyIdentityTests: XCTestCase {
    private func metadata() throws -> LegacyClientMetadata {
        try LegacyClientMetadata(phoneBrand: "FixtureBrand", phoneModel: "FixtureModel", phoneOSVersion: "FixtureOS")
    }

    private func body(_ identity: LegacyClientIdentity, _ huid: String = "SYNTHETIC-HU-0001") throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: identity.reply(toHUID: huid)) as? [String: Any])
    }

    func testReplyHasOnlyLegacyFieldsAndConservativeCapabilities() throws {
        let value = try metadata(); let identity = try LegacyClientIdentity(metadata: value)
        let json = try body(identity)
        XCTAssertEqual(Set(json.keys), Set(["pxcVersion", "phoneUUID", "phoneBrand", "phoneModel", "phoneOsVersion",
                                            "phoneOs", "package", "versionCode", "token", "pubkey", "encryptedHUID",
                                            "bluetoothName", "supportH264IFrame", "supportFunction",
                                            "supportSyncCorrectTime", "appVersionFingerPrint"]))
        XCTAssertEqual(json["phoneUUID"] as? String, value.phoneUUID.uuidString)
        XCTAssertEqual(json["phoneOs"] as? String, "Android")
        XCTAssertEqual(json["package"] as? String, "com.cfmoto.cfmotointernational")
        XCTAssertEqual(json["supportFunction"] as? Int, 0)
        XCTAssertEqual(json["token"] as? Int, 0)
        XCTAssertEqual(json["versionCode"] as? Int, 126)
        XCTAssertEqual(json["supportH264IFrame"] as? Bool, true)
        XCTAssertEqual(json["supportSyncCorrectTime"] as? Bool, false)
        XCTAssertNil(json["HUID"]); XCTAssertNil(json["privateKey"])
    }

    func testStableWithinProviderAndFreshAcrossProviders() throws {
        let first = try LegacyClientIdentity(metadata: metadata())
        let second = try LegacyClientIdentity(metadata: metadata())
        XCTAssertEqual(try first.reply(toHUID: "fixture"), try first.reply(toHUID: "fixture"))
        let a = try body(first), b = try body(second)
        XCTAssertNotEqual(a["pubkey"] as? String, b["pubkey"] as? String)
        XCTAssertNotEqual(a["phoneUUID"] as? String, b["phoneUUID"] as? String)
        XCTAssertNotEqual(try body(first, "other")["encryptedHUID"] as? String, a["encryptedHUID"] as? String)
    }

    func testSPKIEnvelopeAndNativeRawVerification() throws {
        let identity = try LegacyClientIdentity(metadata: metadata())
        for huid in ["SYNTHETIC-HU-0001", " fixture spaces ", "fixture-\u{00e9}-\u{1f680}", "fixture\0tail"] {
            let json = try body(identity, huid)
            let spki = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(json["pubkey"] as? String)))
            let prefix = Data([0x30, 0x81, 0x9f, 0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86,
                               0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00, 0x03, 0x81, 0x8d, 0x00])
            XCTAssertEqual(spki.count, 162); XCTAssertEqual(spki.prefix(prefix.count), prefix)
            let attributes: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
                                             kSecAttrKeyClass as String: kSecAttrKeyClassPublic]
            let publicKey = try XCTUnwrap(SecKeyCreateWithData(Data(spki.dropFirst(prefix.count)) as CFData,
                                                              attributes as CFDictionary, nil))
            let signed = try XCTUnwrap(Data(base64Encoded: try XCTUnwrap(json["encryptedHUID"] as? String)))
            XCTAssertEqual(signed.count, 128)
            XCTAssertTrue(SecKeyVerifySignature(publicKey, .rsaSignatureDigestPKCS1v15Raw,
                                                Data(huid.utf8) as CFData, signed as CFData, nil))
            XCTAssertFalse(SecKeyVerifySignature(publicKey, .rsaSignatureMessagePKCS1v15SHA256,
                                                 Data(huid.utf8) as CFData, signed as CFData, nil))
        }
    }

    func testByteLimitAcceptsBoundaryAndRejectsEmptyOrOversized() throws {
        let identity = try LegacyClientIdentity(metadata: metadata())
        for huid in [String(repeating: "a", count: 117), String(repeating: "\u{00e9}", count: 58) + "x"] {
            XCTAssertNoThrow(try identity.reply(toHUID: huid))
        }
        for huid in ["", String(repeating: "a", count: 118), String(repeating: "\u{00e9}", count: 59),
                     String(repeating: "a", count: 1_000_000)] {
            XCTAssertThrowsError(try identity.reply(toHUID: huid)) { XCTAssertEqual($0 as? LegacyIdentityError, .invalidHUID) }
        }
        XCTAssertNoThrow(try identity.reply(toHUID: "still-valid"))
    }

    func testMetadataRejectsControlsAndOversizedUTF8() throws {
        for value in ["", "fixture\0tail", "fixture\ntail", "fixture\u{7f}", String(repeating: "a", count: 65),
                      String(repeating: "\u{00e9}", count: 33)] {
            for index in 0..<3 {
                var fields = ["brand", "model", "os"]; fields[index] = value
                XCTAssertThrowsError(try LegacyClientMetadata(phoneBrand: fields[0], phoneModel: fields[1], phoneOSVersion: fields[2])) {
                    XCTAssertEqual($0 as? LegacyIdentityError, .invalidMetadata)
                }
            }
        }
        XCTAssertNoThrow(try LegacyClientMetadata(phoneBrand: String(repeating: "a", count: 64),
                                                 phoneModel: " fixture ", phoneOSVersion: "os"))
    }

    func testRedactedDescriptionsDoNotExposeMetadataOrKey() throws {
        let value = try metadata(); let identity = try LegacyClientIdentity(metadata: value)
        for text in [String(describing: value), String(reflecting: value), String(describing: identity), String(reflecting: identity)] {
            XCTAssertTrue(text.contains("redacted"))
            XCTAssertFalse(text.contains(value.phoneUUID.uuidString)); XCTAssertFalse(text.contains("FixtureBrand"))
            XCTAssertFalse(text.contains(try XCTUnwrap(try body(identity)["pubkey"] as? String)))
        }
    }

    func testNegotiatorUsesProviderAndPropagatesBoundedFailure() throws {
        let identity = try LegacyClientIdentity(metadata: metadata()); let negotiator = Negotiator(identity: identity)
        let request = try JSONSerialization.data(withJSONObject: ["HUID": "SYNTHETIC-HU-0001"])
        let result = try negotiator.handle(.pxc(PXCFrame(command: 0x10010, body: request)), on: .pxcControl)
        XCTAssertEqual(result.evidence, [.identity]); XCTAssertEqual(result.replies.count, 1)
        guard case .pxc(let reply) = result.replies[0] else { return XCTFail("Expected PXC") }
        XCTAssertEqual(reply.command, 0x10011); XCTAssertEqual(reply.body, try identity.reply(toHUID: "SYNTHETIC-HU-0001"))
        let tooLong = try JSONSerialization.data(withJSONObject: ["HUID": String(repeating: "a", count: 118)])
        XCTAssertThrowsError(try negotiator.handle(.pxc(PXCFrame(command: 0x10010, body: tooLong)), on: .pxcControl)) {
            XCTAssertEqual($0 as? LegacyIdentityError, .invalidHUID)
        }
        XCTAssertThrowsError(try Negotiator().handle(.pxc(PXCFrame(command: 0x10010, body: request)), on: .pxcControl)) {
            XCTAssertEqual($0 as? ProtocolError, .identityUnavailable)
        }
    }

    func testUnsupportedKeysFailClosed() throws {
        let rsaAttributes: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
                                            kSecAttrKeySizeInBits as String: 1024, kSecAttrIsPermanent as String: false]
        let rsaKey = try XCTUnwrap(SecKeyCreateRandomKey(rsaAttributes as CFDictionary, nil))
        let publicKey = try XCTUnwrap(SecKeyCopyPublicKey(rsaKey))
        XCTAssertThrowsError(try LegacyClientIdentity(metadata: metadata(), privateKey: publicKey)) {
            XCTAssertEqual($0 as? LegacyIdentityError, .unsupportedKey)
        }
        for bits in [2048, 3072] {
            let attributes: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
                                             kSecAttrKeySizeInBits as String: bits,
                                             kSecAttrIsPermanent as String: false]
            let key = try XCTUnwrap(SecKeyCreateRandomKey(attributes as CFDictionary, nil))
            XCTAssertThrowsError(try LegacyClientIdentity(metadata: metadata(), privateKey: key)) {
                XCTAssertEqual($0 as? LegacyIdentityError, .unsupportedKey)
            }
        }
        let attributes: [String: Any] = [kSecAttrKeyType as String: kSecAttrKeyTypeECSECPrimeRandom,
                                         kSecAttrKeySizeInBits as String: 256, kSecAttrIsPermanent as String: false]
        let key = try XCTUnwrap(SecKeyCreateRandomKey(attributes as CFDictionary, nil))
        XCTAssertThrowsError(try LegacyClientIdentity(metadata: metadata(), privateKey: key)) {
            XCTAssertEqual($0 as? LegacyIdentityError, .unsupportedKey)
        }
    }

    func testConcurrentCallsStayDeterministic() throws {
        final class Results: @unchecked Sendable {
            let lock = NSLock(); var values: [Data] = []
            func append(_ value: Data) { lock.lock(); defer { lock.unlock() }; values.append(value) }
        }
        let identity = try LegacyClientIdentity(metadata: metadata()), results = Results()
        DispatchQueue.concurrentPerform(iterations: 16) { _ in results.append((try? identity.reply(toHUID: "fixture")) ?? Data()) }
        let expected = try identity.reply(toHUID: "fixture")
        XCTAssertEqual(results.values.count, 16); XCTAssertTrue(results.values.allSatisfy { $0 == expected })
    }
}
