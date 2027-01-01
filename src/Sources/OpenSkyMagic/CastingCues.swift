// What a casting hand shows and sounds as pure rules: each MGEF sound kind plays at one
// step of the cast. The release waits for the hand's spell-fire event, as a shout waits
// for its exhale. See docs/skyrim/magic/spellcasting.md#casting-cues.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyMagicInterface

/// MGEF `SNDD` sound kinds (UESP "Skyrim Mod:Mod File Format/MGEF").
nonisolated enum MagicEffectSoundKind: UInt32, Equatable, Sendable, CaseIterable {
    case drawSheathe = 0
    case charge = 1
    case ready = 2
    case release = 3
    case castLoop = 4
    case onHit = 5

    var name: String {
        switch self {
        case .drawSheathe: "Draw/Sheathe"
        case .charge: "Charge"
        case .ready: "Ready"
        case .release: "Release"
        case .castLoop: "Cast Loop"
        case .onHit: "On Hit"
        }
    }
}

/// One hand as the cue rule sees it on one frame.
nonisolated struct CastingHandView: Equatable, Sendable {
    var phase: SpellCastPhase = .idle
    /// The spell the hand is casting, nil while idle.
    var spell: ReferenceKey?
    var isDualCast = false
    /// A concentration spell has no Ready sound.
    var isConcentration = false
    /// The spell has no charge time. Its Charge sound plays anyway.
    var chargesAtOnce = false

    init(
        phase: SpellCastPhase = .idle, spell: ReferenceKey? = nil, isDualCast: Bool = false,
        isConcentration: Bool = false, chargesAtOnce: Bool = false
    ) {
        self.phase = phase
        self.spell = spell
        self.isDualCast = isDualCast
        self.isConcentration = isConcentration
        self.chargesAtOnce = chargesAtOnce
    }
}

/// One thing a casting hand starts or stops.
nonisolated struct CastingCue: Equatable, Sendable {
    enum What: Equatable, Sendable {
        case sound(MagicEffectSoundKind)
        /// The MGEF casting art and light of one hand.
        case art(SpellHand)
    }

    let what: What
    let starts: Bool
    let spell: ReferenceKey

    init(_ what: What, starts: Bool, spell: ReferenceKey) {
        self.what = what
        self.starts = starts
        self.spell = spell
    }
}

nonisolated enum CastingCueRule {
    /// The cues of one hand going from `old` to `new`. `cast` is the spell a release cast
    /// this frame. Of a concentration cast only the player hears a Release sound, when the
    /// spell starts.
    static func cues(
        from old: CastingHandView, to new: CastingHandView, cast: ReferenceKey?,
        isPlayer: Bool = true
    ) -> [CastingCue] {
        let before = old.spell.map { spell in loops(of: old).map { ($0, spell) } } ?? []
        let after = new.spell.map { spell in loops(of: new).map { ($0, spell) } } ?? []
        let stops = before.filter { sound in !after.contains { $0 == sound } }
        let starts = after.filter { sound in !before.contains { $0 == sound } }
        var released = old.isConcentration || new.isConcentration ? nil : cast
        if isPlayer, new.phase == .concentrating, old.phase != .concentrating {
            released = new.spell
        }
        return stops.map { CastingCue(.sound($0.0), starts: false, spell: $0.1) }
            + [released.map { CastingCue(.sound(.release), starts: true, spell: $0) }]
            .compactMap(\.self)
            + starts.map { CastingCue(.sound($0.0), starts: true, spell: $0.1) }
    }

    /// A hand's art goes from the spell that shows it to the one that should: the
    /// spell in a drawn hand. See docs/skyrim/magic/spellcasting.md#hand-art-and-casting-light.
    static func artCues(
        _ hand: SpellHand, shown: ReferenceKey?, wanted: ReferenceKey?
    ) -> [CastingCue] {
        guard shown != wanted else { return [] }
        return [
            shown.map { CastingCue(.art(hand), starts: false, spell: $0) },
            wanted.map { CastingCue(.art(hand), starts: true, spell: $0) }
        ].compactMap(\.self)
    }

    /// The Draw/Sheathe sound of a spell plays from the moment a drawn hand holds it until
    /// no drawn hand does. `old` and `new` are the spells in an actor's drawn hands.
    static func drawCues(from old: Set<ReferenceKey>, to new: Set<ReferenceKey>) -> [CastingCue] {
        old.subtracting(new).sorted()
            .map { CastingCue(.sound(.drawSheathe), starts: false, spell: $0) }
            + new.subtracting(old).sorted()
            .map { CastingCue(.sound(.drawSheathe), starts: true, spell: $0) }
    }

    /// The sounds a hand's phase holds while it lasts. A concentration hand in its ready
    /// phase waits for the spell-fire event, and still charges.
    static func loops(of hand: CastingHandView) -> [MagicEffectSoundKind] {
        switch hand.phase {
        case .idle: []
        case .charging: [.charge]
        case .ready:
            if hand.isConcentration {
                [.charge]
            } else {
                hand.chargesAtOnce ? [.charge, .ready] : [.ready]
            }
        case .concentrating: [.castLoop]
        }
    }
}

/// The graph events a spell release waits for (`0_master.hkx` clips' annotations).
nonisolated public enum SpellFireGraphNames: Sendable {
    public static let left = "MLh_SpellFire_Event"
    public static let right = "MRh_SpellFire_Event"

    /// The staff release clips' spelling, with no hand: it releases the hand a staff holds.
    public static let staff = "Spellfire"

    public static let observedEvents = [left, right, staff]

    static func event(of hand: SpellHand) -> String {
        hand == .left ? left : right
    }
}

/// Holds a released fire-and-forget hand until its spell-fire event, so the spell
/// leaves when the hand is thrown forward.
nonisolated public struct SpellReleaseLatch: Equatable, Sendable {
    public private(set) var waiting: Set<SpellHand> = []

    public init() {}

    public func isWaiting(_ hand: SpellHand) -> Bool {
        waiting.contains(hand)
    }

    /// The hold the caster runtime gets for `hand`: still held while the release waits, with
    /// no time limit. Nothing throws the spell without a graph, so it leaves at once then.
    mutating func hold(
        _ hand: SpellHand, state: (pressed: Bool, phase: SpellCastPhase), fired: Bool,
        hasGraph: Bool
    ) -> Bool {
        let (pressed, phase) = state
        if waiting.contains(hand) {
            guard phase == .ready, !fired, hasGraph else {
                waiting.remove(hand)
                return pressed && phase != .ready
            }
            return true
        }
        guard hasGraph, !pressed, phase == .ready else { return pressed }
        waiting.insert(hand)
        return true
    }
}

/// One cast a release completed.
nonisolated struct CompletedCast: Equatable, Sendable {
    let slot: CastSlot
    let spell: ReferenceKey
}
