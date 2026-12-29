// How an NPC rates a spell for a fight: each effect scores through a fixed table of
// archetype, actor value, hostility, and delivery, and the spell scores their sum.
// See docs/skyrim/ai/ai-spell-use.md#how-the-game-rates-a-spell.

import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMagicInterface

nonisolated public enum NPCSpellRating {
    /// One row of the game's rating table.
    struct Entry: Equatable {
        let archetypes: Set<UInt32>
        /// The primary actor value the row needs, or nil for any.
        let actorValue: Int32?
        let hostile: Bool
        let targetsSelf: Bool
        let weight: Float
        /// True: the row rates the magnitude; false: the effect's cost.
        let usesMagnitude: Bool
        /// Nil for a row that gives a spell no use of its own.
        let kind: CombatMagicKind?
    }

    /// What of the target changes the score of a hostile effect.
    public struct Target: Equatable, Sendable {
        /// The factor its resistances leave of an effect, by the effect's place in the spell.
        public var resistance: [Int: Float] = [:]
        /// It has more than `drainShare` of the value left, and something to spend it on.
        public var losesMagicka = true
        public var losesStamina = true

        public init() {}

        /// Magicka and Stamina damage is of use only above this share of the maximum.
        public static let drainShare: Float = 0.2
        /// `fPlayerMaxResistance` as the rating counts it.
        public static let playerCap: Float = 85

        /// The factor two resistances leave. A weakness raises it.
        public static func factor(_ first: Float, _ second: Float?, isPlayer: Bool) -> Float {
            let values = [first, second ?? 0].map { isPlayer ? min($0, playerCap) : $0 }
            guard values.allSatisfy({ $0.isFinite && $0 < 100 }) else { return 0 }
            return values.reduce(1) { $0 * (1 - $1 / 100) }
        }
    }

    /// The rating of a spell, and the use its deciding effect gives it.
    public struct Rating: Equatable, Sendable {
        public let score: Float
        public let use: CombatMagicUse
        /// The place of the deciding effect in the spell.
        public let effect: Int
    }

    /// One spell effect, as the rating reads it.
    struct RatedEffect: Equatable {
        var archetype: UInt32 = 0
        var actorValue: Int32 = -1
        var secondActorValue: Int32 = -1
        var secondActorValueWeight: Float = 0
        var hostile = false
        var noMagnitude = false
        var noDuration = false
        var magnitude: Float = 0
        var duration: Float = 0
        var cost: Float = 0
        var taperWeight: Float = 0
        var taperDuration: Float = 0
        var scriptAIScore: Float = 0
    }

    /// Value modifier rows also cover absorb, dual value modifier, accumulate
    /// magnitude, and peak value modifier.
    static let valueModifiers: Set<UInt32> = [0, 4, 5, 32, 34]
    static let script: UInt32 = 1
    static let dualValueModifier: UInt32 = 5
    /// `fCombatMagicConcentrationScoreDuration`.
    static let concentrationDuration: Float = 3

    static let table: [Entry] = [
        row(valueModifiers, 24, 1, [.hostile], .attack),
        row(valueModifiers, 25, 0.5, [.hostile]),
        row(valueModifiers, 26, 0.33, [.hostile]),
        row([33], nil, 10, [.hostile], .stagger),
        row([9], nil, 10, [.hostile], .disarm),
        row([10], nil, 10, [.hostile], .command),
        row([42], 1, 5, [.hostile], .banish),
        row([24], 1, 3, [.hostile], .turnUndead),
        row([21], 53, 20, [.hostile, .ratesCost], .paralysis),
        row([1], nil, 1, [.hostile, .ratesCost], .script),
        row(valueModifiers, 24, 1, [.targetsSelf], .restoreHealth),
        row(valueModifiers, 25, 0.33, [.targetsSelf], .restoreMagicka),
        row(valueModifiers, 26, 0.1, [.targetsSelf]),
        row(valueModifiers, 63, 1, [.targetsSelf], .ward),
        row([18], nil, 1, [.targetsSelf, .ratesCost], .summon),
        row([18], nil, 1, [.ratesCost], .summon),
        row([35], nil, 1, [.targetsSelf], .cloak),
        row([12], nil, 1, [.targetsSelf, .ratesCost], .light),
        row([11], 54, 1, [.targetsSelf, .ratesCost], .invisibility),
        row([17], nil, 1, [.targetsSelf, .ratesCost], .boundWeapon),
        row(valueModifiers, 39, 1, [.targetsSelf], .armour),
        row([22], nil, 10, [], .reanimate),
        row([1], nil, 1, [.targetsSelf, .ratesCost], .script)
    ]

    /// What a row matches on, and whether it rates the effect's cost.
    struct RowFlags: OptionSet {
        let rawValue: UInt8
        static let hostile = Self(rawValue: 1)
        static let targetsSelf = Self(rawValue: 2)
        static let ratesCost = Self(rawValue: 4)
    }

    private static func row(
        _ archetypes: Set<UInt32>, _ actorValue: Int32?, _ weight: Float, _ flags: RowFlags,
        _ kind: CombatMagicKind? = nil
    ) -> Entry {
        Entry(
            archetypes: archetypes, actorValue: actorValue, hostile: flags.contains(.hostile),
            targetsSelf: flags.contains(.targetsSelf), weight: weight,
            usesMagnitude: !flags.contains(.ratesCost), kind: kind
        )
    }

    /// The sum of the effect scores, and the use of the best scoring effect that has one. Nil
    /// for a spell an NPC has no use for.
    public static func rating(of source: NPCMagicSource, against target: Target) -> Rating? {
        let delivery = Delivery(
            targetsSelf: source.delivery == .selfTarget,
            concentration: source.castingType == .concentration
        )
        var total: Float = 0
        var best: BestPart?
        for (index, entry) in source.effects.enumerated() {
            guard let effect = rated(entry) else { continue }
            let resistance = effect.hostile ? target.resistance[index] ?? 1 : 1
            for part in parts(of: effect, delivery: delivery, target: target) {
                let score = part.score * resistance
                total += score
                if let kind = part.kind, best.map({ score > $0.score }) ?? true {
                    best = BestPart(score: score, kind: kind, effect: index)
                }
            }
        }
        guard let best else { return nil }
        let item = source.effects[best.effect].item
        return Rating(
            score: total.isFinite ? total : 0,
            use: CombatMagicUse(
                kind: best.kind, duration: delivery.concentration ? 0 : Float(item.duration),
                area: Float(item.area)
            ),
            effect: best.effect
        )
    }

    private struct BestPart {
        let score: Float
        let kind: CombatMagicKind
        let effect: Int
    }

    /// How the spell reaches its receiver.
    struct Delivery {
        let targetsSelf: Bool
        let concentration: Bool
    }

    static func rated(_ effect: ResolvedSpellEffect) -> RatedEffect? {
        guard let data = effect.effect?.effect.data else { return nil }
        return RatedEffect(
            archetype: data.archetype.number,
            actorValue: data.relatedActorValue,
            secondActorValue: data.secondActorValue,
            secondActorValueWeight: data.secondActorValueWeight,
            hostile: data.flags.contains(.hostile),
            noMagnitude: data.flags.contains(.noMagnitude),
            noDuration: data.flags.contains(.noDuration),
            magnitude: effect.item.magnitude,
            duration: Float(effect.item.duration),
            cost: effect.cost,
            taperWeight: data.taperWeight,
            taperDuration: data.taperDuration,
            scriptAIScore: data.scriptAIScore
        )
    }

    struct Part: Equatable {
        let score: Float
        /// Nil when the row has no rule for its use.
        let kind: CombatMagicKind?
    }

    /// The scores of one effect: one, or two for a dual value modifier, which compete on
    /// their own.
    static func parts(
        of effect: RatedEffect, delivery: Delivery, target: Target = Target()
    ) -> [Part] {
        var values = [(index: effect.actorValue, share: Float(1))]
        if effect.archetype == dualValueModifier {
            values.append((effect.secondActorValue, effect.secondActorValueWeight))
        }
        return values.compactMap { value in
            guard let entry = row(of: effect, actorValue: value.index, delivery: delivery)
            else { return nil }
            let score = isOfUse(entry, against: target)
                ? score(of: effect, by: entry, share: value.share, delivery: delivery) : 0
            return Part(score: score.isFinite ? score : 0, kind: entry.kind)
        }
    }

    static func score(
        of effect: RatedEffect, delivery: Delivery, target: Target = Target()
    ) -> Float {
        parts(of: effect, delivery: delivery, target: target).reduce(0) { $0 + $1.score }
    }

    private static func row(
        of effect: RatedEffect, actorValue: Int32, delivery: Delivery
    ) -> Entry? {
        table.first {
            $0.archetypes.contains(effect.archetype) && $0.hostile == effect.hostile
                && $0.targetsSelf == delivery.targetsSelf
                && ($0.actorValue.map { $0 == actorValue } ?? true)
        }
    }

    private static func score(
        of effect: RatedEffect, by entry: Entry, share: Float, delivery: Delivery
    ) -> Float {
        if effect.archetype == script {
            return effect.scriptAIScore * entry.weight
        }
        let magnitude = effect.noMagnitude ? 0 : effect.magnitude
        let value = (entry.usesMagnitude ? magnitude : effect.cost) * share
        return value * duration(of: effect, concentration: delivery.concentration) * entry.weight
    }

    /// Draining a value the target cannot use scores nothing.
    private static func isOfUse(_ entry: Entry, against target: Target) -> Bool {
        guard entry.hostile, entry.archetypes == valueModifiers else { return true }
        return switch entry.actorValue {
        case 25: target.losesMagicka
        case 26: target.losesStamina
        default: true
        }
    }

    /// Concentration counts as 3 s; otherwise the duration, at least 1, plus half the
    /// taper for an effect with both a duration and a magnitude.
    static func duration(of effect: RatedEffect, concentration: Bool) -> Float {
        guard !concentration else { return concentrationDuration }
        var seconds = max(effect.duration, 1)
        if !effect.noDuration, !effect.noMagnitude {
            seconds += effect.taperDuration * effect.taperWeight * 0.5
        }
        return seconds
    }
}
