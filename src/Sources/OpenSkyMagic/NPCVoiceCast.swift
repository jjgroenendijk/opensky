// An NPC's shout as a voice cast: the graph hears `bWantCastVoice`, the actor speaks its
// voice power lines at `fShoutTime1` and `fShoutTime2`, the word's spell fires on the
// graph's `Voice_SpellFire_Event`, and the cast ends when the graph's `IsShouting` is
// false or after `fShoutTimeout`. See docs/skyrim/magic/shouts.md#an-npc-shout.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// One voice power line, by the `DIAL` subtype it is picked from.
nonisolated public enum VoicePowerLine: Equatable, Sendable {
    case startShort, startLong, endShort, endLong

    public var subtype: FourCC {
        switch self {
        case .startShort: "VPSS"
        case .startLong: "VPSL"
        case .endShort: "VPES"
        case .endLong: "VPEL"
        }
    }

    /// The line at `fShoutTime1`: short for one word, long for more.
    public static func start(words: Int) -> Self {
        words > 1 ? .startLong : .startShort
    }

    /// The line at `fShoutTime2`: none for one word.
    public static func end(words: Int) -> Self? {
        switch words {
        case ...1: nil
        case 2: .endShort
        default: .endLong
        }
    }
}

/// What one frame of a voice cast asks for.
nonisolated public enum NPCVoiceStep: Equatable, Sendable {
    case line(VoicePowerLine)
    case fire
    /// The cast is over: the voice is free again.
    case end
}

/// One NPC's voice cast in progress.
nonisolated public struct NPCVoiceCast: Equatable, Sendable {
    public let spell: ReferenceKey
    /// The word slot shouted, 1 to 3.
    public let words: Int
    public private(set) var clock: Float = 0
    public private(set) var hasFired = false
    /// The voice caster lost its spell. The steps run on and end where it would fire.
    public private(set) var isInterrupted = false

    public init(spell: ReferenceKey, words: Int) {
        self.spell = spell
        self.words = min(max(words, 1), 3)
    }

    /// - Returns: false when the spell already left, so nothing is lost.
    public mutating func interrupt() -> Bool {
        guard !hasFired, !isInterrupted else { return false }
        isInterrupted = true
        return true
    }

    /// Moves the clock by `delta`. `heardFire` is true when the graph fired the spell event
    /// this frame. Without the event the spell fires once the graph fallback time passes.
    /// After the spell, `isShouting` false or nil ends the cast; the timeout ends it too.
    public mutating func advance(
        delta: Float, heardFire: Bool, isShouting: Bool?, settings: ShoutSettings
    ) -> [NPCVoiceStep] {
        let before = clock
        clock += delta.isFinite ? max(delta, 0) : 0
        if clock >= settings.timeout {
            return [.end]
        }
        guard !hasFired else { return isShouting == true ? [] : [.end] }
        var steps: [NPCVoiceStep] = []
        if before < settings.secondWordHold, clock >= settings.secondWordHold {
            steps.append(.line(.start(words: words)))
        }
        if
            before < settings.thirdWordHold, clock >= settings.thirdWordHold,
            let end = VoicePowerLine.end(words: words)
        {
            steps.append(.line(end))
        }
        if heardFire || clock >= settings.fireWithoutGraphAfter {
            guard !isInterrupted else { return steps + [.end] }
            hasFired = true
            steps.append(.fire)
        }
        return steps
    }
}
