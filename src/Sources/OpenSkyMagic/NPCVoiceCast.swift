// An NPC's shout as a voice cast: the graph hears `bWantCastVoice` and answers with
// `BeginCastVoice`, the actor speaks its voice power lines and releases at `fShoutTime1` or
// `fShoutTime2`, the word's spell fires on the graph's `Voice_SpellFire_Event`, and the cast
// ends when the graph's `IsShouting` is false or after `fShoutTimeout`.
// See docs/skyrim/magic/shouts.md#an-npc-shout.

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
    /// The actor performs `ActionVoiceRelease`.
    case release
    case fire
    /// The cast is over: the voice is free again.
    case end
}

/// What the actor's graph said to its voice cast since the last frame.
nonisolated public struct VoiceGraphNews: Equatable, Sendable {
    /// `BeginCastVoice`: the timed steps may run.
    public var began = false
    /// `Voice_SpellFire_Event`.
    public var fired = false
    /// `InterruptCast`.
    public var interrupted = false

    public init(began: Bool = false, fired: Bool = false, interrupted: Bool = false) {
        self.began = began
        self.fired = fired
        self.interrupted = interrupted
    }
}

/// One NPC's voice cast in progress.
nonisolated public struct NPCVoiceCast: Equatable, Sendable {
    public let spell: ReferenceKey
    /// The word slot shouted, 1 to 3.
    public let words: Int
    public private(set) var clock: Float = 0
    /// The graph raised `BeginCastVoice`.
    public private(set) var hasBegun = false
    public private(set) var hasReleased = false
    public private(set) var hasFired = false
    private var hasSpokenStart = false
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

    /// Moves the clock by `delta`. The lines and the release wait for `BeginCastVoice`; one
    /// that comes late runs them at once. Only the graph's event fires the spell. After it,
    /// a voice no longer busy with the shout or its breath ends the cast, as does the timeout.
    public mutating func advance(
        delta: Float, news: VoiceGraphNews, isVoiceBusy: Bool, settings: ShoutSettings
    ) -> [NPCVoiceStep] {
        clock += delta.isFinite ? max(delta, 0) : 0
        if clock >= settings.timeout {
            return [.end]
        }
        guard !hasFired else { return isVoiceBusy ? [] : [.end] }
        hasBegun = hasBegun || news.began
        if news.fired {
            // The spell event of a cast that is not released, or that lost its spell, ends it.
            guard hasReleased, !isInterrupted else { return [.end] }
            hasFired = true
            return [.fire]
        }
        guard hasBegun, !hasReleased else { return [] }
        return timedSteps(settings)
    }

    private mutating func timedSteps(_ settings: ShoutSettings) -> [NPCVoiceStep] {
        var steps: [NPCVoiceStep] = []
        if !hasSpokenStart, clock >= settings.secondWordHold {
            hasSpokenStart = true
            steps.append(.line(.start(words: words)))
        }
        guard clock >= ShoutCore.fullChargeHold(unlocked: words, settings: settings)
        else { return steps }
        hasReleased = true
        if let end = VoicePowerLine.end(words: words) {
            steps.append(.line(end))
        }
        return steps + [.release]
    }
}
