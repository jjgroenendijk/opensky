// A spell landing on somebody other than its caster: the payload, the actors it
// reaches, and the resistance-scaled magnitudes. Only hostile effects scale, by
// `magicDamageMultiplier` (<https://en.uesp.net/wiki/Skyrim:Magic_Overview>);
// "Ignore Resistance" skips the step. EFIT area is in feet; the units per foot
// in `MagicAreaSettings` are uncertain. See docs/skyrim/magic/spell-delivery.md.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
import simd

/// What a spell carries with it once it has left the caster.
///
/// Resolved at cast time and never re-derived: a projectile in the air must
/// apply the spell that was cast, not whatever the caster has readied by the
/// time it lands — the same rule `LiveProjectile` already follows for a bow's
/// damage.
nonisolated public struct SpellPayload: Equatable, Sendable {
    /// The SPEL or SCRL that was cast, which is what the applied effects are
    /// sourced to.
    public let spell: ReferenceKey
    /// The plugin every EFID in `entries` is relative to.
    public let sourcePlugin: String
    /// Who cast it, so an applied effect names its caster.
    public let caster: ReferenceKey
    /// The effect list as authored. Magnitudes here are pre-resistance.
    public private(set) var entries: [MagicItemEffect]
    /// Whether any entry's MGEF carries the Hostile flag, resolved at cast time.
    /// What decides whether a landed spell provokes its target.
    public let isHostile: Bool
    /// SPEL's "Ignore Resistance" flag: true skips the resistance step entirely.
    public let ignoresResistance: Bool
    /// The PROJ the MGEF names, as a load-order FormID. Nil for every delivery
    /// that launches nothing.
    public let projectile: FormID?
    /// FULL name or editor ID, for the readout. Never empty.
    public let name: String

    /// Both hands cast it, so `entries` already carry the dual cast scaling.
    public var isDualCast = false
    /// A concentration spell, which an NPC aims with no noise.
    public var isConcentration = false
    /// The spell's own casting type and delivery, which the kill cam paths test.
    public var castingType = MagicEffectCastingType.fireAndForget
    public var delivery = MagicEffectDelivery.aimed
    /// The magicka an absorbing target gains: the spell's base cost.
    public var baseCost: Float = 0
    /// `SPIT` "Disallow Spell Absorb/Reflect": an absorption chance never stops it.
    public var disallowsAbsorb = false
    /// `SPIT` "Area Effect Ignores LOS": bystanders behind a wall are caught too.
    public var areaIgnoresLineOfSight = false
    /// The `MGEF` `IPDS` of the entry that names the projectile: what its impact shows.
    public var impactDataSet: FormID?
    /// That entry's `MGEF` dual-cast scale and `DUAL` art, which only a dual cast uses.
    public var dualCastScale: Float = 1
    public var dualCastArt: DualCastData.Art?
    /// A chain explosion carried it: only the struck actor is reached, with no area search.
    public var skipsAreaSearch = false
    /// The `MGEF` explosion of each entry that has one.
    public var effectExplosions: [SpellEffectExplosion] = []
    /// The effects whose own explosion is a chain explosion: they reach no bystander, and
    /// nobody is searched for when the entry with the largest area is one of them.
    public var chainEffects: Set<FormID> = []
    /// The spell and its magic effects: a `KNAM` check passes when any has the keyword.
    public var keywordForms: [ReferenceKey] = []
    /// The damage a destructible object takes when this spell's projectile strikes it. It
    /// comes from the record, so a dual cast, a skill, or a perk does not change it.
    public var destructionDamage = ObjectHealthDamage()
    /// The explosion its projectile carries.
    public var explosion = SpellExplosion()
    /// A projectile landed it, so that projectile's explosion is the only one.
    public var isFromProjectile = false
    /// The hand it left; nil for a shout, a script's cast, and an object's cast.
    public var hand: SpellHand?
    /// No actor cast it, as for the enchantment of an explosion that no actor owns. The
    /// effects then get no caster, and `caster` names the record.
    public var hasNoCaster = false
    /// A script's fire-and-forget cast teaches the player when an effect of it lands, not at
    /// the cast.
    public var earnsSkillOnLanding = false

    public var source: ActiveEffectSource {
        ActiveEffectSource(kind: .spell, record: spell)
    }

    /// This payload with only the entries that pass `test`.
    public func keeping(_ test: (MagicItemEffect) -> Bool) -> SpellPayload {
        var payload = self
        payload.entries = entries.filter(test)
        return payload
    }

    /// This payload with one magnitude for every entry, or itself for 0.
    public func replacingMagnitude(_ magnitude: Float) -> SpellPayload {
        guard magnitude != 0 else { return self }
        var payload = self
        payload.entries = entries.map {
            MagicItemEffect(
                effect: $0.effect, magnitude: magnitude, area: $0.area, duration: $0.duration,
                conditions: $0.conditions
            )
        }
        return payload
    }

    /// This payload with `entries` as its effect list.
    public func with(_ entries: [MagicItemEffect]) -> SpellPayload {
        var payload = self
        payload.entries = entries
        return payload
    }

    /// This payload carrying a dual cast's `entries`, or itself for nil.
    public func dualCast(_ entries: [MagicItemEffect]?) -> SpellPayload {
        guard let entries else { return self }
        var payload = self
        payload.entries = entries
        payload.isDualCast = true
        return payload
    }

    /// The `PROJ` launched: a dual cast's `DUAL` projectile when it sets one.
    public var launchedProjectile: FormID? {
        isDualCast ? dualCastArt?.projectile ?? projectile : projectile
    }

    /// The `IPDS` an impact shows: a dual cast's `DUAL` impact data set when it sets one.
    public var launchedImpactDataSet: FormID? {
        isDualCast ? dualCastArt?.impactDataSet ?? impactDataSet : impactDataSet
    }

    /// The `EXPL` of a dual cast's `DUAL`, which replaces the one the spell chose.
    public var dualCastExplosion: FormID? {
        isDualCast ? dualCastArt?.explosion : nil
    }

    /// The size of the projectile: the dual-cast scale for a dual cast, unless a `DUAL`
    /// projectile replaces it without the inherit-projectile-scale flag.
    public var projectileScale: Float {
        dualCastScale(replaced: dualCastArt?.projectile != nil, inherits: .projectile)
    }

    /// The size of the explosion, by the same rule with the inherit-explosion-scale flag.
    public var explosionScale: Float {
        dualCastScale(replaced: dualCastArt?.explosion != nil, inherits: .explosion)
    }

    private func dualCastScale(
        replaced: Bool, inherits flag: DualCastData.InheritScale
    ) -> Float {
        guard isDualCast, dualCastScale.isFinite, dualCastScale > 0 else { return 1 }
        if replaced, dualCastArt?.inheritScale.contains(flag) != true {
            return 1
        }
        return dualCastScale
    }
}

/// One actor a landed spell reached, and how far from the impact point it was.
nonisolated public struct SpellHitTarget: Equatable, Sendable {
    public let key: ReferenceKey
    /// Distance from the impact point to the actor's capsule, world units.
    /// Zero for the actor a projectile struck directly.
    public let distance: Float
    /// Whether this actor is the one the delivery named, as opposed to a
    /// bystander an area caught. A direct target receives every entry; a
    /// bystander receives only the entries whose area reaches it.
    public let isDirect: Bool

    public init(key: ReferenceKey, distance: Float = 0, isDirect: Bool = true) {
        self.key = key
        self.distance = distance.isFinite ? max(0, distance) : 0
        self.isDirect = isDirect
    }
}

/// One landed spell, as the world seam receives it.
nonisolated public struct SpellHit: Equatable, Sendable {
    public let payload: SpellPayload
    /// Every actor it reached, direct target first.
    public let targets: [SpellHitTarget]
    /// Where it landed, which a bystander's line of sight is measured from. Nil
    /// when the delivery has no point, such as a script's direct cast.
    public let impact: SIMD3<Float>?

    public init(payload: SpellPayload, targets: [SpellHitTarget], impact: SIMD3<Float>? = nil) {
        self.payload = payload
        self.targets = targets
        self.impact = impact
    }
}

/// How one entry's magnitude was moved by the target's resistances, so a test
/// and a state read can assert the adjustment rather than infer it from a
/// health bar.
nonisolated public struct SpellMagnitudeAdjustment: Equatable, Sendable {
    /// Its display name, for the readout.
    public let name: String
    /// MGEF DATA "Resistance Actor Value", or nil where the record names none.
    public let resistance: Int32?
    public let baseMagnitude: Float
    /// What the base magnitude was multiplied by. 1 when nothing resisted,
    /// 0 for immunity, above 1 for a weakness.
    public let multiplier: Float

    var adjustedMagnitude: Float {
        baseMagnitude * multiplier
    }

    public init(
        name: String,
        resistance: Int32?,
        baseMagnitude: Float,
        multiplier: Float
    ) {
        self.name = name
        self.resistance = resistance
        self.baseMagnitude = baseMagnitude
        self.multiplier = multiplier
    }
}

/// What applying one landed spell did.
nonisolated public struct SpellHitReport: Equatable, Sendable {
    /// Actors the spell was actually applied to.
    public private(set) var targetCount = 0
    /// Timed effects stored across every target.
    public private(set) var storedCount = 0
    /// Effect entries handed to the effect runtime, before it decided what it
    /// could carry out.
    public private(set) var entryCount = 0
    /// Every hostile entry's resistance adjustment, in application order.
    public private(set) var adjustments: [SpellMagnitudeAdjustment] = []
    /// Targets a defence stopped: a wall, an absorption chance, or a ward.
    public private(set) var blockedByWallCount = 0
    public private(set) var absorbedCount = 0
    public private(set) var wardedCount = 0
    /// Ward holders whose ward this spell broke, in target order.
    public private(set) var brokenWards: [ReferenceKey] = []
    /// Every target with a ward up, and what the spell did to the ward, in target order.
    public private(set) var wardHits: [SpellWardHit] = []
    /// Targets that refused an entry, in target order.
    public private(set) var refusals: [SpellTargetRefusal] = []
    /// Entries that landed, and entries skipped for their conditions or an unresolved
    /// effect, across every target.
    public private(set) var landedCount = 0
    public private(set) var skippedCount = 0
    /// Health the hit took off its targets, read from the values the effects wrote.
    public private(set) var healthTaken: Float = 0
    /// What became of each entry on each target, in order.
    public private(set) var entryOutcomes: [String] = []

    /// The magic effects that did not start on each target: renewed, refused, or asleep.
    public private(set) var unseen: [ReferenceKey: Set<ReferenceKey>] = [:]

    public static let none = SpellHitReport()

    public mutating func noteUnseen(_ effects: Set<ReferenceKey>, on target: ReferenceKey) {
        guard !effects.isEmpty else { return }
        unseen[target] = effects
    }

    public mutating func noteBlockedByWall() {
        blockedByWallCount += 1
    }

    public mutating func noteAbsorbed() {
        absorbedCount += 1
    }

    public mutating func noteWarded(_ holder: ReferenceKey, broken: Bool) {
        wardedCount += 1
        if broken {
            brokenWards.append(holder)
        }
        wardHits.append(SpellWardHit(holder: holder, status: broken ? .broken : .absorbed))
    }

    public mutating func noteOutcome(
        landed: Int, skipped: Int, healthTaken: Float, outcomes: [String] = []
    ) {
        entryOutcomes += outcomes
        landedCount += landed
        skippedCount += skipped
        self.healthTaken += healthTaken
    }

    public mutating func noteRefusal(_ refusal: SpellTargetRefusal) {
        refusals.append(refusal)
    }

    /// A spell that is not hostile passed through `holder`'s ward.
    public mutating func noteFriendlyWardHit(_ holder: ReferenceKey) {
        wardHits.append(SpellWardHit(holder: holder, status: .friendly))
    }

    var didApply: Bool {
        targetCount > 0
    }

    public mutating func note(
        target adjustments: [SpellMagnitudeAdjustment],
        entries: Int,
        stored: Int
    ) {
        targetCount += 1
        entryCount += entries
        storedCount += stored
        self.adjustments += adjustments
    }

    public init(
        targetCount: Int = 0,
        storedCount: Int = 0,
        entryCount: Int = 0,
        adjustments: [SpellMagnitudeAdjustment] = []
    ) {
        self.targetCount = targetCount
        self.storedCount = storedCount
        self.entryCount = entryCount
        self.adjustments = adjustments
    }
}

/// The area conversion, as a setting rather than a constant. See the file
/// comment for why the number is uncertain and what would settle it.
nonisolated public struct MagicAreaSettings: Equatable, Sendable {
    /// World units one authored area unit spans. EFIT's area and a target-location
    /// range are in feet, at 22 units a foot (docs/skyrim/magic/spell-delivery.md).
    public var worldUnitsPerAreaUnit: Float

    public static let documentedDefaults = MagicAreaSettings(worldUnitsPerAreaUnit: 22)

    /// The radius an EFIT area covers, world units. Zero for a point effect.
    public func radius(ofArea area: UInt32) -> Float {
        max(0, Float(area) * max(0, worldUnitsPerAreaUnit))
    }
}

/// Who a landed spell reaches.
///
/// Pure functions over values — no world, no clock — so the area rule is a
/// plain arithmetic assertion in a test rather than something only a running
/// session can show.
nonisolated public enum SpellHitTargeting: Sendable {
    /// The widest radius any of `entries` covers, world units. Zero when
    /// every entry is a point effect.
    public static func widestRadius(
        of entries: [MagicItemEffect],
        settings: MagicAreaSettings = .documentedDefaults
    ) -> Float {
        entries.map { settings.radius(ofArea: $0.area) }.max() ?? 0
    }

    /// Every actor `payload` reaches when it lands at `position`. The struck actor
    /// comes first and gets every entry. Bystanders are measured to their capsule.
    /// - Parameter excluding: the caster, matched on key; its own spell never
    ///   catches it.
    public static func targets(
        of payload: SpellPayload,
        landing: (position: SIMD3<Float>, struck: ReferenceKey?),
        candidates: [MeleeTarget],
        excluding shooter: ReferenceKey?,
        settings: MagicAreaSettings = .documentedDefaults
    ) -> [SpellHitTarget] {
        let widest = payload.entries.max { $0.area < $1.area }
        let isChained = widest.map { payload.chainEffects.contains($0.effect) } ?? false
        guard !payload.skipsAreaSearch, !isChained else {
            return targets(
                of: [], landing: landing, candidates: [], excluding: shooter, settings: settings
            )
        }
        return targets(
            of: payload.entries,
            landing: landing,
            candidates: candidates,
            excluding: shooter,
            settings: settings
        )
    }

    /// The same rule for an entry list without a payload, such as a weapon's
    /// contact enchantment.
    public static func targets(
        of entries: [MagicItemEffect],
        landing: (position: SIMD3<Float>, struck: ReferenceKey?),
        candidates: @autoclosure () -> [MeleeTarget],
        excluding shooter: ReferenceKey?,
        settings: MagicAreaSettings = .documentedDefaults
    ) -> [SpellHitTarget] {
        let (position, struck) = landing
        var targets: [SpellHitTarget] = []
        if let struck, struck != shooter {
            targets.append(SpellHitTarget(key: struck, distance: 0, isDirect: true))
        }
        let radius = widestRadius(of: entries, settings: settings)
        guard radius > 0 else { return targets }
        let bystanders = candidates()
            .filter { $0.key != shooter && $0.key != struck }
            .map { (key: $0.key, distance: distance(from: position, to: $0)) }
            .filter { $0.distance <= radius }
            // By distance, then by key, so two actors at the same remove are
            // always applied to in the same order — the tie-break rule the
            // impact query and the interaction raycaster both follow.
            .sorted { ($0.distance, $0.key) < ($1.distance, $1.key) }
        targets += bystanders.map {
            SpellHitTarget(key: $0.key, distance: $0.distance, isDirect: false)
        }
        return targets
    }

    /// Distance from `position` to `target`'s capsule surface, never negative.
    public static func distance(from position: SIMD3<Float>, to target: MeleeTarget) -> Float {
        let segment = target.segment
        let axis = segment.second - segment.first
        let lengthSquared = simd_length_squared(axis)
        let closest: SIMD3<Float> = if lengthSquared > Float.ulpOfOne {
            segment.first + axis * min(max(
                simd_dot(position - segment.first, axis) / lengthSquared, 0
            ), 1)
        } else {
            segment.first
        }
        return max(0, simd_distance(position, closest) - max(0, target.capsule.radius))
    }
}

/// One spell meeting a ward, with Papyrus `OnWardHit`'s `aiStatus`
/// (<https://ck.uesp.net/wiki/OnWardHit_-_ObjectReference>).
nonisolated public struct SpellWardHit: Equatable, Sendable {
    nonisolated public enum Status: Int32, Sendable {
        case friendly = 0
        case absorbed = 1
        case broken = 2
    }

    public let holder: ReferenceKey
    public let status: Status

    public init(holder: ReferenceKey, status: Status) {
        self.holder = holder
        self.status = status
    }
}

/// A target that refused some of a spell's entries.
nonisolated public struct SpellTargetRefusal: Equatable, Sendable {
    public let target: ReferenceKey
    /// Level-capped entries, such as Calm, that met a target above their level.
    public let levelCapRefusals: Int
    /// The target refused every entry tried on it.
    public let refusedAll: Bool

    public init(target: ReferenceKey, levelCapRefusals: Int, refusedAll: Bool) {
        self.target = target
        self.levelCapRefusals = levelCapRefusals
        self.refusedAll = refusedAll
    }
}
