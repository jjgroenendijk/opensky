// An NPC's shout as a voice cast: the graph hears `bWantCastVoice`, the actor speaks its
// voice power lines at `fShoutTime1` and `fShoutTime2`, and the word's spell fires on the
// graph's `Voice_SpellFire_Event`. See docs/engine/shouts.md#an-npc-shout.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// The graph bool a caster sets to start a voice cast.
nonisolated public enum NPCVoiceGraphNames: Sendable {
    public static let wantCastVoice = "bWantCastVoice"
}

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
    static func start(words: Int) -> Self {
        words > 1 ? .startLong : .startShort
    }

    /// The line at `fShoutTime2`: none for one word.
    static func end(words: Int) -> Self? {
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
}

/// One NPC's voice cast in progress.
nonisolated public struct NPCVoiceCast: Equatable, Sendable {
    public let spell: ReferenceKey
    /// The word slot shouted, 1 to 3.
    public let words: Int
    public private(set) var clock: Float = 0
    public private(set) var hasFired = false

    public init(spell: ReferenceKey, words: Int) {
        self.spell = spell
        self.words = min(max(words, 1), 3)
    }

    /// Moves the clock by `delta`. `heardFire` is true when the graph fired the spell event
    /// this frame. Without the event the spell fires once the graph fallback time passes.
    public mutating func advance(
        delta: Float, heardFire: Bool, settings: ShoutSettings
    ) -> [NPCVoiceStep] {
        guard !hasFired else { return [] }
        let before = clock
        clock += delta.isFinite ? max(delta, 0) : 0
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
            hasFired = true
            steps.append(.fire)
        }
        return steps
    }
}
