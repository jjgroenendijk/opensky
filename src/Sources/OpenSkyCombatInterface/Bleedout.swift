public import OpenSkyFormatsESM

/// What zero health does to one actor.
nonisolated public enum ZeroHealthOutcome: Equatable, Sendable {
    case dies
    /// `StartDeferredKill` holds the death until `EndDeferredKill`.
    case deferred
    case bleedsOut

    /// An essential actor always bleeds out. A protected one bleeds out unless the player
    /// dealt the last blow (UESP "Skyrim:Protected NPCs").
    public init(flags: ActorBase.Flags, isKilledByPlayer: Bool) {
        let isSpared = flags.contains(.essential)
            || flags.contains(.protected) && !isKilledByPlayer
        self = isSpared ? .bleedsOut : .dies
    }
}
