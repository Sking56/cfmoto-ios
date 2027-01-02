/// A transient rerouting message displayed on dashboard artwork.
public enum RerouteNotice: Sendable, Equatable {
    case none, calculating, unavailable, restored
}
