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
    /// The `DIAL` subtypes of the voice power lines spoken, in order.
    public var lines: [String] = []

    public init(spell: ReferenceKey?, words: Int, seconds: Float, recoverySeconds: Float) {
        self.spell = spell
        self.words = words
        self.seconds = seconds
        self.recoverySeconds = recoverySeconds
    }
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
