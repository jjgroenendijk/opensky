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

    public init(spell: ReferenceKey?, words: Int, seconds: Float, recoverySeconds: Float) {
        self.spell = spell
        self.words = words
        self.seconds = seconds
        self.recoverySeconds = recoverySeconds
    }
}
