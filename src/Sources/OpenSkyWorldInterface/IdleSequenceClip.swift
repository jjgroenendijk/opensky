public import OpenSkyFormatsESM

/// One clip of an idle sequence.
nonisolated public struct IdleSequenceClip: Equatable, Sendable {
    public let idle: ResolvedFormID
    public let event: String
    /// Nil while the clip loads.
    public let travel: IdleClipTravel?

    public init(idle: ResolvedFormID, event: String, travel: IdleClipTravel?) {
        self.idle = idle
        self.event = event
        self.travel = travel
    }
}
