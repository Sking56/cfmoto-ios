import Foundation

public enum SessionChannel: Hashable, Sendable {
    case pxcControl, pxcData, mediaControl, mediaData
}

public protocol ClientIdentityProvider: Sendable {
    func reply(toHUID huid: String) throws -> Data
}

// Retain only numeric format fields. The trailing bytes can contain identity material.
public struct CaptureRequest: Equatable, Sendable {
    public let width: UInt16
    public let height: UInt16
    public let fps: Int32
    public let encoder: Int32?
    public let codecSupport: UInt32?
    public let byteCount: Int

    public init?(body: Data) {
        guard body.count >= 8 else { return nil }
        width = body.littleUInt16(at: 0)
        height = body.littleUInt16(at: 2)
        fps = Int32(bitPattern: body.littleUInt32(at: 4))
        encoder = body.count >= 12 ? Int32(bitPattern: body.littleUInt32(at: 8)) : nil
        codecSupport = body.count >= 16 ? body.littleUInt32(at: 12) : nil
        byteCount = body.count
    }
}

public struct CaptureConfiguration: Equatable, Sendable {
    public let width: UInt16
    public let height: UInt16
    public let framesPerSecond: Int32
    public let encoder: Int32
    public let extensionFlag: UInt8

    public init(body: Data, allowCompact: Bool = false, dashboardRate: Bool = false) throws {
        guard body.count >= 30 || (allowCompact && (body.count == 8 || body.count >= 12)) else { throw ProtocolError.invalidPayload }
        guard let request = CaptureRequest(body: body) else { throw ProtocolError.invalidPayload }
        let width = request.width & 0xfff0
        let height = request.height & 0xfff0
        // Media 17 has no rate field. Use the profile's 30 fps for absent or
        // out-of-range hints, preserving lower positive rates on the dashboard.
        let fps: Int32 = dashboardRate && !(1...30).contains(request.fps) ? 30 : request.fps
        let requestedEncoder = request.encoder ?? 2
        let encoder: Int32 = requestedEncoder == 0 ? 2 : requestedEncoder
        guard width > 0, height > 0, width <= 4096, height <= 4096,
              (1...60).contains(fps), encoder == 2 else { throw ProtocolError.unsupportedCapture }
        self.width = width; self.height = height; self.framesPerSecond = fps
        self.encoder = encoder; self.extensionFlag = body.count >= 30 ? body[body.startIndex + 29] : 0
    }

    public var replyBody: Data {
        var bytes = Data(); bytes.appendLittle(UInt32(bitPattern: encoder))
        bytes.appendLittle(width); bytes.appendLittle(height); bytes.append(extensionFlag)
        return bytes
    }
}

public struct NegotiationResult: Sendable {
    public let replies: [WireFrame]
    public let evidence: [HandshakeEvidence]
    public let capture: CaptureConfiguration?
    public let requestsKeyframe: Bool
    public let requestsFrame: Bool
}

// Clock sync has a 16-byte little-endian prefix and a 29-byte local timestamp.
// Keep the dashboard's time unless the clock has no usable starting value.
enum DashboardClock {
    static func reply(to request: Data, now: Date = Date(), zone: TimeZone = .current) throws -> Data {
        guard request.count <= 262_144 - 16 else { throw ProtocolError.frameTooLarge }
        var body = Data(request)
        if body.count < 16 {
            body = Data()
            for word: UInt32 in [0xffff_fffe, 0, 1, 0] { body.appendLittle(word) }
        }
        if body.count < 45 { body.append(Data(repeating: 0, count: 45 - body.count)) }
        let field = body.dropFirst(16).prefix(29)
        let epoch = ["1969-", "1970-", "1971-"].contains { field.starts(with: $0.utf8) }
        if !epoch && field.contains(where: { $0 != 0 && $0 != 32 }) { return body }

        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.timeZone = zone
        formatter.dateFormat = "yyyy-MM-dd HH:mm:ss.SSS"
        let stamp = formatter.string(from: now) + "000000"
        guard stamp.utf8.count == 29 else { throw ProtocolError.invalidPayload }
        body.replaceSubrange(16..<45, with: stamp.utf8)
        return body
    }
}

public struct Negotiator: Sendable {
    private let identity: (any ClientIdentityProvider)?

    private let dashboard: Bool

    public init(identity: (any ClientIdentityProvider)? = nil, dashboard: Bool = false) {
        self.identity = identity
        self.dashboard = dashboard
    }

    public static func wakeAccepted(_ frame: PXCFrame) throws -> Bool {
        guard frame.command == 0x70000011 else { throw ProtocolError.unsupportedCommand }
        struct Reply: Decodable { let status: Bool }
        guard let reply = try? JSONDecoder().decode(Reply.self, from: frame.body) else {
            throw ProtocolError.invalidPayload
        }
        return reply.status
    }

    public func handle(_ frame: WireFrame, on channel: SessionChannel) throws -> NegotiationResult {
        var evidence: [HandshakeEvidence] = []
        var replies: [WireFrame] = []
        var capture: CaptureConfiguration?
        var keyframe = false, pull = false
        // On the dashboard both media sockets use ReqBase. Dispatch by command,
        // leaving the transport to send each reply over the requesting socket.
        let role: SessionChannel
        if dashboard, channel == .mediaControl || channel == .mediaData, case .media(let media) = frame {
            role = media.command == 112 || media.command == 114 ? .mediaData : .mediaControl
        } else {
            role = channel
        }
        switch (role, frame) {
        case (.pxcControl, .pxc(let request)), (.pxcData, .pxc(let request)):
            switch request.command {
            case 0x10000 where channel == .pxcControl:
                try requireEmpty(request.body); replies = [.pxc(PXCFrame(command: 0x10001))]; evidence = [.pxcControl]
            case 0x20000 where channel == .pxcData:
                try requireEmpty(request.body); replies = [.pxc(PXCFrame(command: 0x20001))]; evidence = [.pxcData]
            case 0x10010:
                struct Request: Decodable { let HUID: String?; let huid: String? }
                guard let value = try? JSONDecoder().decode(Request.self, from: request.body),
                      let huid = value.HUID ?? value.huid, !huid.isEmpty, huid.utf8.count <= 1024,
                      value.huid == nil || value.huid == huid else { throw ProtocolError.invalidPayload }
                guard let identity else { throw ProtocolError.identityUnavailable }
                let body = try identity.reply(toHUID: huid)
                guard body.count <= 65_535,
                      (try? JSONSerialization.jsonObject(with: body)) is [String: Any] else {
                    throw ProtocolError.invalidPayload
                }
                replies = [.pxc(PXCFrame(command: 0x10011, body: body))]; evidence = [.identity]
            case 0x10020, 0x10040, 0x103a0, 0x103b0, 0x10430, 0x10450, 0x10460,
                 0x10470, 0x104a0, 0x10690, 0x10750, 0x10780:
                // Empty receipt only for these known requests. Never parse, log or use
                // notification bodies, which may include service credentials.
                replies = [.pxc(PXCFrame(command: request.command + 1))]
            case 0x10600 where dashboard:
                let body = try DashboardClock.reply(to: request.body)
                replies = [.pxc(PXCFrame(command: 0x10601, body: body))]
            case 0x103e0:
                struct Request: Decodable { let sn: String }
                struct Reply: Encodable {
                    let isOk = true, errCode = 0, errMsg = ""
                    let id: String
                    let client_set = "easy_conn"
                }
                guard let value = try? JSONDecoder().decode(Request.self, from: request.body),
                      !value.sn.isEmpty, value.sn.utf8.count <= 1024 else { throw ProtocolError.invalidPayload }
                let body = try JSONEncoder().encode(Reply(id: value.sn))
                replies = [.pxc(PXCFrame(command: 0x103e1)), .pxc(PXCFrame(command: 0x201c0, body: body))]
                evidence = [.checkSN]
            case 0x201c1:
                break // Terminal acknowledgement, no response or additional evidence.
            case 0x70000000:
                try requireEmpty(request.body); replies = [.pxc(PXCFrame(command: 0x70000001))]
            case 0x70000001:
                try requireEmpty(request.body)
            default: throw ProtocolError.unsupportedCommand
            }
        case (.mediaControl, .media(let request)):
            let command: Int16
            var body = Data()
            switch request.command {
            case 16:
                let configuration = try CaptureConfiguration(body: request.body, allowCompact: dashboard, dashboardRate: dashboard)
                capture = configuration
                body = configuration.replyBody; command = 17; evidence = [.captureConfiguration]
            case 48:
                if !dashboard { try requireEmpty(request.body) }
                body.appendLittle(UInt32(3)); body.appendLittle(UInt32(1))
                command = 49; evidence = [.version]
            case 64:
                if !dashboard { try requireEmpty(request.body) }
                command = 65
            case 96:
                guard dashboard || (try? JSONSerialization.jsonObject(with: request.body)) is [String: Any] else {
                    throw ProtocolError.invalidPayload
                }
                body = Data("{\"state\":0}".utf8); command = 97
            case 128:
                if !dashboard { try requireEmpty(request.body) }
                command = 129; evidence = [.h264]
            default: throw ProtocolError.unsupportedCommand
            }
            replies = [.media(MediaFrame(command: command, body: body))]
        case (.mediaData, .media(let request)):
            if !dashboard { try requireEmpty(request.body) }
            switch request.command {
            case 112: replies = [.media(MediaFrame(command: 113))]; keyframe = true
            case 114: pull = true
            default: throw ProtocolError.unsupportedCommand
            }
        default: throw ProtocolError.wrongChannel
        }
        return NegotiationResult(replies: replies, evidence: evidence, capture: capture,
                                 requestsKeyframe: keyframe, requestsFrame: pull)
    }

    private func requireEmpty(_ body: Data) throws {
        guard body.isEmpty else { throw ProtocolError.invalidPayload }
    }
}
