// The event registrations of a script in a save
// (docs/skyrim/scripting/papyrus-registrations.md#what-a-save-keeps).

public import OpenSkyFormatsESM

nonisolated public struct PapyrusSavedRegistration: Equatable, Sendable {
    /// The raw values are the bytes in a save.
    public enum SightMode: UInt8, Equatable, Sendable {
        /// Every gain and every loss.
        case both = 0
        /// The first check that sees the target, then the registration ends.
        case singleGain
        /// The first check that does not see the target, then the registration ends.
        case singleLost
    }

    public enum Kind: Equatable, Sendable {
        case sleep
        case trackedStats
        /// `sees` is the state of the last check, nil before the first one.
        case lineOfSight(viewer: ReferenceKey, target: ReferenceKey, mode: SightMode, sees: Bool?)
        case animationEvent(sender: ReferenceKey, name: String)
        /// An update timer of a magic effect's script. `PTMR` holds those of other scripts.
        case timer(PapyrusUpdateTimerSlot, interval: Double, remaining: Double)
    }

    /// The object the script is on, or the actor under the effect.
    public var target: ReferenceKey
    /// The effect's number on the actor. Nil for a script on an object.
    public var effect: UInt64?
    public var script: String
    public var kind: Kind

    public init(target: ReferenceKey, effect: UInt64? = nil, script: String, kind: Kind) {
        self.target = target
        self.effect = effect
        self.script = script
        self.kind = kind
    }
}
