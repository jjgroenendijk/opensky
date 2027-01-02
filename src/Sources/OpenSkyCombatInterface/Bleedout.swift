public import OpenSkyFormatsESM

/// What zero health does to one actor.
nonisolated public enum ZeroHealthOutcome: Equatable, Sendable {
    case dies
    /// A kill move or a flight holds the death; the health decides again when it ends.
    case deferred
    /// `StartDeferredKill` or a mount holds the death. Once tried, it comes when the hold ends,
    /// with the player as the killer (docs/skyrim/world/mount-death.md).
    case held
    case bleedsOut
    /// The actor gets 30% of its base health and does not go down.
    case spared

    /// An essential actor always bleeds out. A protected one bleeds out unless the player
    /// dealt the last blow (UESP "Skyrim:Protected NPCs"). `isHelpless` is an unconscious or
    /// restrained actor.
    public init(flags: ActorBase.Flags, isKilledByPlayer: Bool, isHelpless: Bool = false) {
        let survives = flags.contains(.essential)
            || flags.contains(.protected) && !isKilledByPlayer
        self = survives ? isHelpless ? .spared : .bleedsOut : .dies
    }
}

/// The health of one actor as the bleedout rules read it, in points.
nonisolated public struct BleedoutHealth: Equatable, Sendable {
    /// An actor that is down never has less.
    public static let lowest: Float = -30
    /// The share of its base health a helpless essential actor gets at zero.
    public static let sparedShare: Float = 0.3

    public var current: Float
    public var permanentMaximum: Float
    /// The share of the class or the `ACBS` override; nil for `fBleedoutDefault`.
    public var thresholdShare: Float?

    public init(current: Float, permanentMaximum: Float, thresholdShare: Float? = nil) {
        self.current = current
        self.permanentMaximum = permanentMaximum
        self.thresholdShare = thresholdShare
    }
}
