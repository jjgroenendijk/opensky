// One magic effect acting on an actor. The Recover flag picks the mode
// (<https://ck.uesp.net/wiki/Magic_Effect>): `modifier` holds a temporary slice
// and returns it on expiry; `perSecond` pays out each frame and reverses nothing.
// A zero-duration effect applies once and is stored only while a cast holds it. A taper keeps it
// going
// past its duration. See docs/skyrim/magic/active-effects.md.

import Foundation
public import OpenSkyFormatsESM

/// Which kind of record handed an effect to an actor.
///
/// The raw values are the save encoding and must not be renumbered.
nonisolated public enum ActiveEffectSourceKind: UInt32, CaseIterable, Hashable, Sendable {
    /// An ALCH ingestible — a potion, a poison, food or drink.
    case potion = 0
    /// An INGR ingredient eaten raw.
    case ingredient = 1
    /// A SPEL or SCRL cast at the actor (issues 19.7 and 19.8).
    case spell = 2
    /// An ENCH enchantment that fired.
    case enchantment = 3
    /// A SPEL an owned PERK grants as a constant ability. Not `spell`, because
    /// losing the perk removes it, not a dispel.
    case perk = 4
    /// A SPEL of type ability the actor knows. It lasts while the spell is known.
    case ability = 5
    /// A SPEL ability an `MGEF` equip ability grants while its item is in a casting slot.
    case equipAbility = 6

    public var describedName: String {
        switch self {
        case .potion: "potion"
        case .ingredient: "ingredient"
        case .spell: "spell"
        case .enchantment: "enchantment"
        case .perk: "perk"
        case .ability: "ability"
        case .equipAbility: "equip ability"
        }
    }
}

/// What applied an effect: the kind of record and which record it was.
///
/// The record travels as a `ReferenceKey` rather than a `FormID` for the reason
/// `QuestRuntimeState` keys a QUST that way — the key is already load-order
/// resolved and already has a save encoding, and a base record that belongs to
/// no cell is exactly what it addresses.
nonisolated public struct ActiveEffectSource: Equatable, Hashable, Sendable {
    public let kind: ActiveEffectSourceKind
    /// The ALCH, INGR, SPEL or ENCH record the effect list came from.
    public let record: ReferenceKey

    public init(kind: ActiveEffectSourceKind, record: ReferenceKey) {
        self.kind = kind
        self.record = record
    }
}

/// How a timed effect maintains itself over its duration. See the file header
/// for the cited rule that selects between the first two.
///
/// The raw values are the save encoding and must not be renumbered.
nonisolated public enum ActiveEffectMode: UInt32, CaseIterable, Hashable, Sendable {
    /// Recover set: the magnitude is held in the temporary modifier slot for
    /// the whole duration and handed back on expiry.
    case modifier = 0
    /// Recover clear: each step pays the magnitude times its seconds into the value, and
    /// nothing is taken back.
    case perSecond = 1
    /// A constant effect: held in the temporary slot like `modifier`, with no timer.
    /// Armor enchantments must be constant (<https://ck.uesp.net/wiki/Enchantment>),
    /// so only taking the item off removes it.
    case constant = 2
    /// A constant effect with Recover clear: it pays like `perSecond`, with no timer.
    case constantPerSecond = 3

    /// Whether this mode owns a slice of its actor values' temporary modifier
    /// slot for as long as the effect exists.
    public var ownsModifierSlot: Bool {
        self == .modifier || self == .constant
    }

    public var isConstant: Bool {
        self == .constant || self == .constantPerSecond
    }
}

/// One actor value an effect acts on.
///
/// A Value Modifier or Peak Value Modifier effect has exactly one of these; a
/// Dual Value Modifier has two, the second already scaled by the MGEF's second
/// actor-value weight.
nonisolated public struct ActiveEffectValue: Equatable, Sendable {
    /// Vanilla actor-value table index, as `ActorValueIdentity` numbers it.
    public let index: Int32
    /// EFIT magnitude for this value, always non-negative. Which direction it
    /// moves the value is the effect's `isDetrimental` flag, not this number's
    /// sign, because that is how the record spells it.
    public let magnitude: Float
    /// How much of `index`'s temporary modifier slot this effect currently
    /// owns, signed. Always zero for a `perSecond` effect, which owns no slot.
    public private(set) var applied: Float

    public init(index: Int32, magnitude: Float, applied: Float = 0) {
        self.index = index
        self.magnitude = magnitude.isFinite ? max(0, magnitude) : 0
        self.applied = applied.isFinite ? applied : 0
    }

    /// This value recorded as owning `amount` of the modifier slot.
    public func owning(_ amount: Float) -> ActiveEffectValue {
        ActiveEffectValue(index: index, magnitude: magnitude, applied: amount)
    }
}

/// One effect currently acting on one actor.
///
/// A value type: the component stores an array of them and every mutation
/// returns a new one, which is what lets the runtime compute a whole tick and
/// write the result once.
nonisolated public struct ActiveEffect: Equatable, Sendable {
    /// Per-actor application number, ascending, from `ActiveEffectState`. Two
    /// doses of one potion are two effects. Per component, so a save needs no allocator.
    public let sequence: UInt64
    public let source: ActiveEffectSource
    /// The MGEF this is an application of.
    public let effect: ReferenceKey
    /// The actor that applied it, where one is known. Nil for a potion the
    /// player drank, which nobody cast.
    public let caster: ReferenceKey?
    public let mode: ActiveEffectMode
    /// MGEF Detrimental: the magnitude is taken off the actor value rather than
    /// added to it.
    public let isDetrimental: Bool
    /// EFIT duration in seconds. Always above zero for a timed effect — a
    /// zero-duration one applies once and is never stored — and normally zero
    /// for a `constant` effect, which no duration bounds.
    public let duration: Float
    /// What happens after `duration`; `.none` ends the effect there.
    public let taper: EffectTaper
    /// Seconds since application, capped at `lifetime`.
    public private(set) var elapsed: Float
    /// The actor values this effect acts on, in the order the MGEF names them.
    public private(set) var values: [ActiveEffectValue]
    /// Peak Value Modifier's second associated item: the keyword two effects
    /// must share before the weaker of them waits.
    public let stackKeyword: ReferenceKey?
    /// The entry's conditions failed at the last check, so the effect holds no
    /// slot and pays nothing until they pass. Not saved: the next check sets it.
    public private(set) var isSuspended = false
    /// The cast was dual, which `EffectWasDualCast` reads.
    public var wasDualCast = false
    /// Set for an effect that a held concentration spell keeps alive.
    public var held: HeldEffect?

    public init(
        sequence: UInt64,
        source: ActiveEffectSource,
        effect: ReferenceKey,
        caster: ReferenceKey? = nil,
        mode: ActiveEffectMode,
        isDetrimental: Bool,
        duration: Float,
        taper: EffectTaper = .none,
        elapsed: Float = 0,
        values: [ActiveEffectValue],
        stackKeyword: ReferenceKey? = nil
    ) {
        self.sequence = sequence
        self.source = source
        self.effect = effect
        self.caster = caster
        self.mode = mode
        self.isDetrimental = isDetrimental
        self.duration = duration.isFinite ? max(0, duration) : 0
        self.taper = taper
        let lifetime = self.duration + taper.duration
        self.elapsed = elapsed.isFinite ? min(max(0, elapsed), lifetime) : 0
        self.values = values
        self.stackKeyword = stackKeyword
    }

    /// Whether nothing but an explicit removal ends this effect.
    public var isConstant: Bool {
        mode.isConstant
    }

    /// Seconds left before the effect expires. Zero for a constant effect,
    /// which has no remaining duration to report; ask `isConstant` first.
    public var remaining: Float {
        max(0, lifetime - elapsed)
    }

    /// The duration and the taper after it.
    public var lifetime: Float {
        duration + taper.duration
    }

    /// Whether its cast alone ends it, and no time.
    public var isBoundToCast: Bool {
        switch held?.end {
        case .cast: true
        case .castInReach: duration <= 0
        case .time, nil: false
        }
    }

    /// Whether the end of its cast ends it.
    public var endsWithCast: Bool {
        switch held?.end {
        case .cast, .castInReach: true
        case .time, nil: false
        }
    }

    public var isExpired: Bool {
        !isConstant && !isBoundToCast && elapsed >= lifetime
    }

    /// The largest magnitude the effect carries, which is what the Peak Value
    /// Modifier stacking rule compares.
    public var peakMagnitude: Float {
        values.map(\.magnitude).max() ?? 0
    }

    /// Tolerance for counting a whole second. Sixty 1/60 s steps sum to just under
    /// one second, which made effects expire a step late and skip their last payout.
    /// A millisecond is far above the error and far below what a player sees.
    public static let secondTolerance: Float = 1e-3

    /// This effect advanced by `seconds`, clamped at its lifetime.
    ///
    /// An effect with less than half a step left is snapped to its duration
    /// rather than left a microsecond short: it cannot survive another step
    /// either way, and the snap is what makes expiry land on the step the
    /// duration names instead of the one after it.
    public func advanced(by seconds: Float) -> ActiveEffect {
        guard !isConstant, seconds.isFinite, seconds > 0 else { return self }
        var copy = self
        let next = elapsed + seconds
        guard !isBoundToCast else {
            copy.elapsed = next
            return copy
        }
        copy.elapsed = lifetime - next < seconds / 2 ? lifetime : min(lifetime, next)
        return copy
    }

    /// Whether the time since `earlier` passed a full second, which tests the entry's
    /// conditions again (docs/skyrim/magic/held-spells.md#conditions-while-it-is-held).
    public func passedSecond(since earlier: ActiveEffect) -> Bool {
        func whole(_ seconds: Float) -> Int {
            Int((seconds + Self.secondTolerance).rounded(.down))
        }
        return whole(elapsed) > whole(earlier.elapsed)
    }

    /// The share of the magnitude paid by the step of `seconds` that led here from `earlier`.
    /// The step is cut to the time that was left (docs/skyrim/magic/active-effects.md).
    public func payout(since earlier: ActiveEffect, over seconds: Float) -> Float {
        guard !mode.ownsModifierSlot else { return 0 }
        guard !isConstant, !isBoundToCast else { return seconds }
        let step = lifetime > 0 ? elapsed - earlier.elapsed : seconds
        return step * taper.share(left: lifetime - elapsed)
    }

    /// This effect recording that it now owns `amounts[index]` of each named
    /// value's temporary modifier slot.
    public func owningModifiers(_ amounts: [Int32: Float]) -> ActiveEffect {
        var copy = self
        copy.values = values.map { value in
            guard let amount = amounts[value.index] else { return value }
            return value.owning(amount)
        }
        return copy
    }

    /// This effect suspended or resumed. A suspended effect owns no slot.
    public func suspended(_ suspended: Bool) -> ActiveEffect {
        var copy = self
        copy.isSuspended = suspended
        if suspended {
            copy.values = values.map { $0.owning(0) }
        }
        return copy
    }

    /// The signed change one application of `value` makes to an actor value.
    public func delta(of value: ActiveEffectValue) -> Float {
        isDetrimental ? -value.magnitude : value.magnitude
    }
}

nonisolated extension ActiveEffect {
    /// This effect from its start again, as a recast that extends it leaves it.
    public func restarted() -> ActiveEffect {
        var copy = self
        copy.elapsed = 0
        return copy
    }

    /// This effect after another hit of its held spell. A hit that the conditions refuse
    /// leaves its clock running.
    public func renewed(accepted: Bool) -> ActiveEffect {
        var copy = accepted ? restarted() : self
        copy.held?.renewals &+= 1
        return copy
    }

    /// This effect with each magnitude multiplied by `factor`.
    public func scalingMagnitudes(by factor: Float) -> ActiveEffect {
        var copy = self
        copy.values = values.map {
            ActiveEffectValue(
                index: $0.index, magnitude: $0.magnitude * factor, applied: $0.applied
            )
        }
        return copy
    }
}
