// The fake `CasterWorld` for the cast-loop, delivery, and readout suites.
// Answers are stored values and actions are recorded, because the suites check
// what a cast handed the world, not what the world did with it.

@testable public import OpenSkyFormatsESM
@testable public import OpenSkyGameData
@testable public import OpenSkyMagic
@testable public import OpenSkyMagicInterface
public import OpenSkyPhysics
@testable public import OpenSkyProgressionInterface
import simd

@MainActor
public final class FakeCasterWorld: CasterWorld {
    public struct Application: Equatable {
        public let source: ActiveEffectSource
        public let caster: ReferenceKey
        public let target: ReferenceKey

        public init(
            source: ActiveEffectSource,
            caster: ReferenceKey,
            target: ReferenceKey
        ) {
            self.source = source
            self.caster = caster
            self.target = target
        }
    }

    public var castingGameDay: Int32 = 0
    /// How many timed effects each application reports storing.
    public var storedPerApplication = 1
    /// False makes every projectile launch fail, which is what a spell whose
    /// MGEF names no resolvable PROJ does.
    public var canFireProjectile = true
    /// What the caster's aim ray finds. `.none` reaches nobody.
    public var aim = SpellAim.none
    /// Whom a touch spell lands on.
    public var touched: ReferenceKey?
    /// The actors a self cast with an area can reach, the caster among them.
    public var candidates: [MeleeTarget] = []
    public var playerHoldsSomething = false
    /// How many timed effects each landed spell reports storing, per target.
    public var storedPerHitTarget = 1

    /// Skill uses the cast loop reported, recorded rather than converted.
    public private(set) var skillUses: [SkillUseEvent] = []

    @discardableResult
    public func reportSkillUse(_ use: SkillUseEvent) -> Float {
        skillUses.append(use)
        return 0
    }

    public private(set) var applications: [Application] = []
    /// The entry list each self application carried, in order.
    public private(set) var appliedEntries: [[MagicItemEffect]] = []
    public private(set) var firedProjectiles: [SpellPayload] = []
    public private(set) var spellHits: [SpellHit] = []
    public private(set) var aimRanges: [Float] = []
    /// Who each aim query was made for.
    public private(set) var aimCasters: [ReferenceKey] = []

    public init() {}

    public func applyCastEffects(
        _ entries: [MagicItemEffect],
        origin: (plugin: String, source: ActiveEffectSource),
        caster: ReferenceKey,
        on target: ActorValueHolder
    ) -> Int {
        let source = origin.source
        appliedEntries.append(entries)
        applications.append(Application(
            source: source,
            caster: caster,
            target: target.key
        ))
        return storedPerApplication
    }

    public func touchTarget(of _: ReferenceKey) -> ReferenceKey? {
        touched
    }

    public func spellHitCandidates() -> [MeleeTarget] {
        candidates
    }

    @discardableResult
    public func fireSpellProjectile(_ payload: SpellPayload) -> Bool {
        guard canFireProjectile else { return false }
        firedProjectiles.append(payload)
        return true
    }

    public func aimedSpellTarget(within range: Float, for caster: ReferenceKey) -> SpellAim {
        aimRanges.append(range)
        aimCasters.append(caster)
        return aim
    }

    @discardableResult
    public func applySpellHit(_ hit: SpellHit) -> SpellHitReport {
        spellHits.append(hit)
        var report = SpellHitReport()
        for _ in hit.targets {
            report.note(
                target: [],
                entries: hit.payload.entries.count,
                stored: storedPerHitTarget
            )
        }
        return report
    }
}
