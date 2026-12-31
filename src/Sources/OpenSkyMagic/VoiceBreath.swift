// What outlasts the frame a shout's spell fires in: the breath of a concentration spell, and
// what a Shout package waits for. See docs/skyrim/magic/shouts.md#an-npc-shout.

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface

/// A concentration shout after its spell fired, until its cast time is over.
nonisolated struct VoiceBreath: Sendable {
    /// How often a concentration spell without a flame applies again
    /// (docs/skyrim/magic/spellcasting.md).
    static let renewSeconds: Float = 0.25

    let spell: ResolvedSpell
    private(set) var seconds: Float = 0
    private var sinceRenewal: Float = 0

    init(spell: ResolvedSpell) {
        self.spell = spell
    }

    /// The spell's cast time; 0 sets no limit.
    var isOver: Bool {
        let limit = spell.data?.castDuration ?? 0
        return limit > 0 && seconds >= limit
    }

    /// - Returns: true when the spell applies again.
    mutating func advance(_ delta: Float) -> Bool {
        seconds += delta
        sinceRenewal += delta
        guard sinceRenewal >= Self.renewSeconds, !isOver else { return false }
        sinceRenewal = 0
        return true
    }
}

/// The shout one Shout package asked for.
nonisolated struct PackageShout: Equatable, Sendable {
    /// A package that stopped asking has ended, and the next one starts afresh.
    static let forgottenAfter: Float = 1

    var hasFired = false
    /// The retry clock: past the retry delay the procedure starts again.
    private var clock: Float = 0
    private let busyLimit: Float
    private let retryDelay: Float
    private var sinceAsked: Float = 0

    /// A busy voice counts only for a shout that just turns the head.
    init(justHeadtracks: Bool, settings: ShoutSettings) {
        busyLimit = justHeadtracks ? settings.minAimSeconds : 0
        retryDelay = settings.retryDelay
    }

    mutating func asked() {
        sinceAsked = 0
    }

    /// - Returns: false once the shout is lost or nobody asks for it any more.
    mutating func advance(_ delta: Float, isCasting: Bool) -> Bool {
        sinceAsked += delta
        if isCasting {
            clock = max(clock, min(clock + delta, busyLimit))
        } else if !hasFired {
            clock += delta
        }
        return clock <= retryDelay && sinceAsked < Self.forgottenAfter
    }

    func progress(isCasting: Bool) -> PackageShoutProgress {
        hasFired && !isCasting ? .spoken : .waiting
    }
}
