// What the state read shows of an NPC's voice cast.

public import OpenSkyFormatsESM

/// One NPC's voice: the shout it casts now, if any, and the recovery left.
nonisolated public struct NPCVoiceCastReadout: Equatable, Sendable {
    /// The word's spell; nil once it fired and the voice recovers.
    public let spell: ReferenceKey?
    public let words: Int
    /// Seconds since the cast started.
    public let seconds: Float
    public let recoverySeconds: Float
    /// The full length of the player's running recovery; nil for an NPC.
    public var recoveryLength: Float?
    /// The `DIAL` subtypes of the voice power lines spoken, in order.
    public var lines: [String] = []
    /// Seconds the breath of a concentration shout has lasted; nil without a breath.
    public var breathSeconds: Float?

    public init(spell: ReferenceKey?, words: Int, seconds: Float, recoverySeconds: Float) {
        self.spell = spell
        self.words = words
        self.seconds = seconds
        self.recoverySeconds = recoverySeconds
    }
}

/// A default action of the voice. The idle tree under it picks the event for the body
/// (docs/skyrim/magic/shouts.md#voice-actions).
nonisolated public enum VoiceAction: String, Sendable {
    case start = "ActionVoice"
    case release = "ActionVoiceRelease"
    case interrupt = "ActionVoiceInterrupt"
}

/// How far the shout a Shout package asked for is.
nonisolated public enum PackageShoutProgress: Equatable, Sendable {
    /// The voice casts, or has just gone quiet without its spell.
    case waiting
    /// The spell fired and the voice is free.
    case spoken
}

/// The graph bools a voice cast reads and writes (docs/skyrim/magic/shouts.md#an-npc-shout).
nonisolated public enum NPCVoiceGraphNames: Sendable {
    /// Set to start a voice cast.
    public static let wantCastVoice = "bWantCastVoice"
    /// Read after the spell fired: false, or missing, ends the cast.
    public static let isShouting = "IsShouting"
    /// The combat AI casts a shout only while this is true; missing reads false.
    public static let voiceReady = "bVoiceReady"
}
