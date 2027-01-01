import Foundation
import Security
#if canImport(OpenCFMotoCore)
import OpenCFMotoCore
#endif

public enum LegacyIdentityError: String, Error, Sendable {
    case invalidMetadata, invalidHUID, keyGenerationFailed, unsupportedKey
    case publicKeyExportFailed, signatureFailed, replyEncodingFailed
}

public struct LegacyClientMetadata: Sendable, CustomStringConvertible, CustomDebugStringConvertible {
    public let phoneUUID: UUID
    public let phoneBrand: String
    public let phoneModel: String
    public let phoneOSVersion: String

    public init(phoneUUID: UUID = UUID(), phoneBrand: String, phoneModel: String, phoneOSVersion: String) throws {
        for value in [phoneBrand, phoneModel, phoneOSVersion] {
            guard !value.isEmpty, value.utf8.prefix(65).count <= 64,
                  !value.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else {
                throw LegacyIdentityError.invalidMetadata
            }
        }
        self.phoneUUID = phoneUUID; self.phoneBrand = phoneBrand
        self.phoneModel = phoneModel; self.phoneOSVersion = phoneOSVersion
    }

    public var description: String { "LegacyClientMetadata(identity: redacted)" }
    public var debugDescription: String { description }
}

// Legacy Android compatibility candidate for the explicit dashboard test; never selected by the app's simulator session.
public final class LegacyClientIdentity: ClientIdentityProvider, @unchecked Sendable,
                                         CustomStringConvertible, CustomDebugStringConvertible {
    public static let maximumHUIDBytes = 117
    private static let algorithm: SecKeyAlgorithm = .rsaSignatureDigestPKCS1v15Raw
    private let lock = NSLock()
    private let privateKey: SecKey
    private let publicKeyBase64: String
    private let metadata: LegacyClientMetadata

    public convenience init(metadata: LegacyClientMetadata) throws {
        let attributes: [String: Any] = [
            kSecAttrKeyType as String: kSecAttrKeyTypeRSA,
            kSecAttrKeySizeInBits as String: 1024,
            kSecPrivateKeyAttrs as String: [kSecAttrIsPermanent as String: false],
            kSecPublicKeyAttrs as String: [kSecAttrIsPermanent as String: false]
        ]
        var error: Unmanaged<CFError>?
        guard let key = SecKeyCreateRandomKey(attributes as CFDictionary, &error) else {
            _ = error?.takeRetainedValue()
            throw LegacyIdentityError.keyGenerationFailed
        }
        try self.init(metadata: metadata, privateKey: key)
    }

    init(metadata: LegacyClientMetadata, privateKey: SecKey) throws {
        guard let publicKey = SecKeyCopyPublicKey(privateKey),
              let attributes = SecKeyCopyAttributes(publicKey) as? [String: Any],
              attributes[kSecAttrKeyType as String] as? String == kSecAttrKeyTypeRSA as String,
              attributes[kSecAttrKeyClass as String] as? String == kSecAttrKeyClassPublic as String,
              attributes[kSecAttrKeySizeInBits as String] as? Int == 1024,
              SecKeyGetBlockSize(privateKey) == 128,
              SecKeyIsAlgorithmSupported(privateKey, .sign, Self.algorithm) else {
            throw LegacyIdentityError.unsupportedKey
        }
        var error: Unmanaged<CFError>?
        guard let exported = SecKeyCopyExternalRepresentation(publicKey, &error) else {
            _ = error?.takeRetainedValue()
            throw LegacyIdentityError.publicKeyExportFailed
        }
        let pkcs1 = exported as Data
        guard (128...256).contains(pkcs1.count) else { throw LegacyIdentityError.publicKeyExportFailed }
        self.privateKey = privateKey; self.metadata = metadata
        publicKeyBase64 = Self.subjectPublicKeyInfo(pkcs1).base64EncodedString()
    }

    public func reply(toHUID huid: String) throws -> Data {
        let message = Data(huid.utf8.prefix(Self.maximumHUIDBytes + 1))
        guard !message.isEmpty, message.count <= Self.maximumHUIDBytes else {
            throw LegacyIdentityError.invalidHUID
        }
        lock.lock(); defer { lock.unlock() }
        var error: Unmanaged<CFError>?
        guard let signed = SecKeyCreateSignature(privateKey, Self.algorithm, message as CFData, &error),
              CFDataGetLength(signed) == 128 else {
            _ = error?.takeRetainedValue()
            throw LegacyIdentityError.signatureFailed
        }
        let reply = Reply(metadata: metadata, pubkey: publicKeyBase64,
                          encryptedHUID: (signed as Data).base64EncodedString())
        let encoder = JSONEncoder(); encoder.outputFormatting = [.sortedKeys]
        do { return try encoder.encode(reply) }
        catch { throw LegacyIdentityError.replyEncodingFailed }
    }

    public var description: String { "LegacyClientIdentity(legacy compatibility, identity: redacted)" }
    public var debugDescription: String { description }

    // Security exports RSA as PKCS#1; the wire field requires the X.509 SPKI envelope.
    private static func subjectPublicKeyInfo(_ pkcs1: Data) -> Data {
        let rsaAlgorithm = Data([0x30, 0x0d, 0x06, 0x09, 0x2a, 0x86, 0x48, 0x86,
                                 0xf7, 0x0d, 0x01, 0x01, 0x01, 0x05, 0x00])
        func der(_ tag: UInt8, _ body: Data) -> Data {
            let length = body.count
            let bytes: [UInt8] = length < 128 ? [UInt8(length)] :
                (length < 256 ? [0x81, UInt8(length)] : [0x82, UInt8(length >> 8), UInt8(length & 255)])
            return Data([tag] + bytes) + body
        }
        return der(0x30, rsaAlgorithm + der(0x03, Data([0]) + pkcs1))
    }

    private struct Reply: Encodable {
        let pxcVersion = "1.0.2"
        let phoneUUID: String
        let phoneBrand: String
        let phoneModel: String
        let phoneOsVersion: String
        let phoneOs = "Android"
        let `package` = "com.cfmoto.cfmotointernational"
        let versionCode = 126
        let token = 0
        let pubkey: String
        let encryptedHUID: String
        let bluetoothName = "OpenCfMoto"
        let supportH264IFrame = true
        let supportFunction = 0
        let supportSyncCorrectTime = false
        let appVersionFingerPrint = "opencfmoto-poc"

        init(metadata: LegacyClientMetadata, pubkey: String, encryptedHUID: String) {
            phoneUUID = metadata.phoneUUID.uuidString; phoneBrand = metadata.phoneBrand
            phoneModel = metadata.phoneModel; phoneOsVersion = metadata.phoneOSVersion
            self.pubkey = pubkey; self.encryptedHUID = encryptedHUID
        }
    }
}
