import CryptoKit
import Foundation
import Network
import Security

public enum ReceiverError: Error, Equatable, Sendable {
    case invalidCode, connection, protocolViolation, deadline, finished
}

public struct ReceiverConfiguration: Sendable {
    public let host: String
    public let port: UInt16
    public let certificatePin: Data
    public let token: Data
    public let loopbackTest: Bool

    public init(code: String, loopbackTest: Bool = false) throws {
        guard code.utf8.count <= 256, let url = URLComponents(string: code),
              url.scheme == "cfmoto-capture-v1", url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil, let host = url.host,
              let address = IPv4Address(host), let port = url.port, (1...65535).contains(port) else { throw ReceiverError.invalidCode }
        let octets = Array(address.rawValue)
        let local = octets[0] == 10 || (octets[0] == 172 && (16...31).contains(octets[1])) ||
            (octets[0] == 192 && octets[1] == 168)
        guard loopbackTest ? octets == [127, 0, 0, 1] : local,
              octets[3] != 0, octets[3] != 255 else { throw ReceiverError.invalidCode }
        let parts = url.path.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[0].isEmpty,
              let pin = Self.hex(String(parts[1]), size: 32), let token = Self.hex(String(parts[2]), size: 16) else { throw ReceiverError.invalidCode }
        self.host = host; self.port = UInt16(port); certificatePin = pin; self.token = token; self.loopbackTest = loopbackTest
    }

    private static func hex(_ text: String, size: Int) -> Data? {
        let bytes = Array(text.utf8)
        guard bytes.count == size * 2 else { return nil }
        func nibble(_ value: UInt8) -> UInt8? {
            if (48...57).contains(value) { return value - 48 }
            if (97...102).contains(value) { return value - 87 }
            return nil
        }
        var result = Data()
        for index in stride(from: 0, to: bytes.count, by: 2) {
            guard let high = nibble(bytes[index]), let low = nibble(bytes[index + 1]) else { return nil }
            result.append(high * 16 + low)
        }
        return result
    }
}

// Network state is serial; the lock only makes terminal admission synchronous with Stop.
public final class CaptureReceiver: @unchecked Sendable {
    private let queue = DispatchQueue(label: "org.opencfmoto.capture-receiver")
    private let lock = NSLock()
    private var terminal = false
    private var started = false
    private let configuration: ReceiverConfiguration
    private var connection: NWConnection?
    private var timer: DispatchSourceTimer?
    private var timerGeneration: UInt64 = 0
    private var sessionTimer: DispatchSourceTimer?
    private var input = Data()
    private var ready = false
    private var writing = false
    private let pull: @Sendable () -> Data?
    private let sent: @Sendable (Bool) -> Void
    private let status: @Sendable (String) -> Void
    private let ended: @Sendable (ReceiverError) -> Void

    public init(configuration: ReceiverConfiguration, pull: @escaping @Sendable () -> Data?,
                sent: @escaping @Sendable (Bool) -> Void, status: @escaping @Sendable (String) -> Void,
                ended: @escaping @Sendable (ReceiverError) -> Void) {
        self.configuration = configuration; self.pull = pull; self.sent = sent; self.status = status; self.ended = ended
    }

    public func start() { queue.async { self.connect() } }

    private func live() -> Bool { lock.lock(); defer { lock.unlock() }; return !terminal }

    public func stop() {
        lock.lock(); terminal = true; let connection = connection; lock.unlock()
        connection?.cancel()
        queue.async { self.cleanup() }
    }

    private func connect() {
        guard live(), !started else { return }
        started = true
        let tls = NWProtocolTLS.Options()
        let pin = configuration.certificatePin
        sec_protocol_options_set_min_tls_protocol_version(tls.securityProtocolOptions, .TLSv12)
        sec_protocol_options_set_verify_block(tls.securityProtocolOptions, { _, trust, complete in
            let reference = sec_trust_copy_ref(trust).takeRetainedValue()
            guard let chain = SecTrustCopyCertificateChain(reference) as? [SecCertificate], let leaf = chain.first else {
                complete(false); return
            }
            let bytes = SecCertificateCopyData(leaf) as Data
            complete(Data(SHA256.hash(data: bytes)) == pin)
        }, queue)
        let parameters = NWParameters(tls: tls, tcp: NWProtocolTCP.Options())
        if !configuration.loopbackTest { parameters.requiredInterfaceType = .wifi }
        let connection = NWConnection(host: NWEndpoint.Host(configuration.host), port: NWEndpoint.Port(rawValue: configuration.port)!, using: parameters)
        lock.lock()
        guard !terminal else { lock.unlock(); connection.cancel(); return }
        self.connection = connection
        lock.unlock()
        status("Connecting")
        armDeadline()
        let sessionTimer = DispatchSource.makeTimerSource(queue: queue)
        sessionTimer.schedule(deadline: .now() + 120)
        sessionTimer.setEventHandler { [weak self] in self?.finish(.deadline) }
        self.sessionTimer = sessionTimer; sessionTimer.resume()
        connection.stateUpdateHandler = { [weak self] state in
            guard let self, self.live() else { return }
            switch state {
            case .ready:
                self.send(Data("CPR1".utf8) + self.configuration.token, frame: false) { self.read() }
            case .failed, .cancelled: self.finish(.connection)
            default: break
            }
        }
        connection.start(queue: queue)
    }

    private func read() {
        guard live(), let connection, !writing else { return }
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4 - input.count) { [weak self] bytes, _, eof, error in
            guard let self, self.live() else { return }
            if let bytes { self.input.append(bytes) }
            guard error == nil, !eof else { self.finish(.connection); return }
            guard self.input.count <= 4 else { self.finish(.protocolViolation); return }
            if self.input.count < 4 { self.read(); return }
            let command = self.input; self.input.removeAll(keepingCapacity: true)
            if !self.ready {
                guard command == Data("RDY1".utf8) else { self.finish(.protocolViolation); return }
                self.ready = true; self.status("Connected"); self.armDeadline(); self.read()
            } else if command == Data("STOP".utf8) {
                self.finish(.finished)
            } else if command == Data("NEXT".utf8) {
                let frame = self.pull()
                guard frame.map({ !$0.isEmpty && $0.count <= 1_048_576 }) ?? true else { self.finish(.protocolViolation); return }
                let length = UInt32(frame?.count ?? 0)
                var packet = Data((0..<4).map { UInt8(truncatingIfNeeded: length >> (8 * $0)) })
                if let frame { packet.append(frame) }
                self.send(packet, frame: frame != nil) { self.read() }
            } else { self.finish(.protocolViolation) }
        }
    }

    private func send(_ bytes: Data, frame: Bool, completion: @escaping @Sendable () -> Void) {
        lock.lock()
        guard !terminal, !writing, let connection else { lock.unlock(); return }
        writing = true
        connection.send(content: bytes, completion: .contentProcessed { [weak self] error in
            guard let self, self.live() else { return }
            self.writing = false
            guard error == nil else { self.finish(.connection); return }
            self.sent(frame); self.armDeadline(); completion()
        })
        lock.unlock()
        armDeadline()
    }

    private func armDeadline() {
        timer?.cancel(); timerGeneration &+= 1
        let generation = timerGeneration
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 10)
        timer.setEventHandler { [weak self] in
            guard let self, self.live(), self.timerGeneration == generation else { return }
            self.finish(.deadline)
        }
        self.timer = timer; timer.resume()
    }

    private func finish(_ error: ReceiverError) {
        lock.lock()
        guard !terminal else { lock.unlock(); return }
        terminal = true
        lock.unlock()
        cleanup(); ended(error)
    }

    private func cleanup() {
        timerGeneration &+= 1; timer?.cancel(); timer = nil
        sessionTimer?.cancel(); sessionTimer = nil
        lock.lock(); let connection = connection; self.connection = nil; lock.unlock()
        connection?.stateUpdateHandler = nil; connection?.cancel()
        input.removeAll(); ready = false; writing = false
    }
}
