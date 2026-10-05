import Foundation

public enum CaptureScope: String, CaseIterable, Sendable {
    case fullDisplay, currentApplication
}

public enum CapturePhase: String, Sendable {
    case idle, selecting, starting, capturing, stopping, failed, blocked
}

public struct CaptureDeadline: Sendable {
    private var token: UInt64 = 0
    private var active = false
    public init() {}
    public mutating func arm() -> UInt64 { token &+= 1; active = true; return token }
    public mutating func cancel() { token &+= 1; active = false }
    public func accepts(_ token: UInt64) -> Bool { active && token == self.token }
}

public struct CaptureState: Sendable {
    public private(set) var generation: UInt64 = 0
    public private(set) var phase: CapturePhase = .idle
    public private(set) var scope: CaptureScope = .fullDisplay
    public var canStart: Bool { phase == .idle || phase == .failed }

    public init() {}

    @discardableResult
    public mutating func request(_ scope: CaptureScope) -> UInt64? {
        guard canStart else { return nil }
        generation &+= 1
        self.scope = scope
        phase = .selecting
        return generation
    }

    @discardableResult
    public mutating func selected(_ token: UInt64) -> Bool {
        guard token == generation, phase == .selecting else { return false }
        phase = .starting
        return true
    }

    @discardableResult
    public mutating func started(_ token: UInt64) -> Bool {
        guard token == generation, phase == .starting else { return false }
        phase = .capturing
        return true
    }

    public mutating func cancelled(_ token: UInt64) {
        guard token == generation, phase == .selecting else { return }
        generation &+= 1
        phase = .idle
    }

    @discardableResult
    public mutating func stop() -> UInt64 {
        generation &+= 1
        phase = [.starting, .capturing, .stopping, .blocked].contains(phase) ? .stopping : .idle
        return generation
    }

    public mutating func failed(_ token: UInt64, resourcePending: Bool) {
        guard token == generation else { return }
        generation &+= 1
        phase = resourcePending ? .blocked : .failed
    }

    public mutating func settled(_ token: UInt64) {
        guard token == generation else { return }
        if phase == .stopping { phase = .idle }
        else if phase == .blocked { phase = .failed }
    }
}
