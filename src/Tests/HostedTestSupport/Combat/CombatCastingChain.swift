// The world a fighting caster runs in: one NPC, one player, a spellbook, a
// cast loop, and a real `ActiveEffectRuntime`, headless. It does what the
// app's casting bridge does, so `CombatLoopCastingTests` tests the pipeline.
// Both test bundles use it: synthetic `SpellbookFixture` records, or the
// install's stores. Nothing here is extracted game data.

import Foundation
@testable public import OpenSkyActors
@testable public import OpenSkyActorsInterface
@testable public import OpenSkyBehavior
@testable public import OpenSkyCombat
public import OpenSkyCombatFixtures
@testable public import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable public import OpenSkyFormatsESM
@testable public import OpenSkyGameData
@testable public import OpenSkyMagic
import OpenSkyMagicFixtures
@testable public import OpenSkyMagicInterface
@testable import OpenSkyPhysics
@testable import OpenSkyProgressionInterface
import OpenSkyWorldConditions
@testable import OpenSkyWorldState
import simd

@MainActor
public final class CombatCastingChain {
    public static let caster = ReferenceKey.plugin(name: "base.esm", objectID: 0x0901)
    public static let casterBase = FormID(0x0000_0F01)

    public let spellbook: SpellbookRuntime
    public let values: ActorValueRuntime
    public private(set) lazy var caster = CasterRuntime(
        spellbook: spellbook, values: values, world: self
    )
    public private(set) lazy var combat = CombatLoopRuntime(settings: .synthetic, world: self)
    public var effects: ActiveEffectRuntime

    /// Where the two stand. The player never moves in these cases; the caster
    /// is placed where a case wants it and stays there, because the mover is
    /// 16.4's and a fake that walked would be simulating it.
    public var playerFeet = SIMD3<Float>()
    public var casterFeet = SIMD3<Float>(1200, 0, 0)
    /// The caster's heading, which a turn of the combat loop sets.
    public var casterHeading: Float = 0
    public var casterIsDead = false
    public var hostility: [ReferenceKey: ActorHostility] = [CombatCastingChain.caster: .hostile]

    public private(set) var castsBegun = 0
    /// Every projectile a cast put in the air, and every spell that landed.
    public private(set) var firedProjectiles: [SpellPayload] = []
    public private(set) var spellHits: [SpellHit] = []
    /// What each landed spell did to its targets, in landing order.
    public private(set) var spellHitReports: [SpellHitReport] = []
    public private(set) var resumedPackages: [ReferenceKey] = []
    private var effectSeconds: Double = 0

    /// Over `SpellbookFixture`'s synthetic records.
    public convenience init() throws {
        let index = try SpellbookFixture.index()
        let store = WorldStateStore()
        let values = SpellbookFixture.values(store: store)
        try self.init(
            spellbook: SpellbookFixture.runtime(store: store).0,
            values: values,
            effects: ActiveEffectRuntime(
                values: values,
                effects: SpellbookFixture.effectStore(index: index),
                conditions: ConditionContext(functions: .standard)
            )
        )
    }

    /// Over whatever records the caller indexed, which is how the real-data
    /// suite drives the same pipeline against the install.
    public init(
        spellbook: SpellbookRuntime,
        values: ActorValueRuntime,
        effects: ActiveEffectRuntime
    ) {
        self.spellbook = spellbook
        self.values = values
        self.effects = effects
        combat.behaviorSettings = CombatBehaviorSettings(blockChance: 0)
    }

    /// The caster's holder, which is an actor rather than the player so the
    /// player's own damage cap never enters the arithmetic.
    public var casterHolder: ActorValueHolder {
        ActorValueHolder(key: Self.caster, subject: .actor(base: Self.casterBase), cell: nil)
    }

    /// Teaches the caster one fixture spell.
    public func teach(_ objectID: UInt32) {
        spellbook.learn(SpellbookFixture.key(objectID), on: casterHolder)
    }

    /// Grants a whole authored list, which is what the combat loop does the
    /// first time an actor is asked what it can cast.
    public func grant(_ spells: [ReferenceKey]) {
        spellbook.grant(spells, to: casterHolder)
    }

    /// The attack spells the caster could use from where it is standing.
    public var attacks: [CombatMagicItem] {
        Magic(chain: self).facts(of: Self.caster, against: .player).items
            .filter { $0.use.kind == .attack }
    }

    /// Advances the fight and every cast in flight by `seconds`, in the fixed
    /// steps the runtime itself uses.
    public func advance(seconds: Float) {
        var elapsed: Float = 0
        while elapsed < seconds {
            let step = CombatLoopRuntime.fixedStepSeconds
            combat.advance(by: step)
            caster.advance(delta: step, on: casterHolder)
            // A spell with a duration pays its damage per second, so effects tick too.
            effects.advance(
                delta: step, accumulator: &effectSeconds, over: [.player, casterHolder]
            )
            elapsed += step
        }
    }

    public var playerHealth: Float {
        values.current(of: .player).health
    }

    public var casterMagicka: Float {
        values.current(of: casterHolder).magicka
    }
}

// MARK: - The fight

extension CombatCastingChain: StillCombatWorld {
    public var combatGroups: any CombatGroupWorld {
        AwareCombatGroups(world: self)
    }

    public func combatStamina(of _: ReferenceKey) -> Float? {
        nil
    }

    public func combatShieldRating(of _: ReferenceKey) -> Float? {
        nil
    }

    public func combatPlayerMelee() -> CombatPlayerMelee? {
        nil
    }

    public func sayCombatBash(by _: ReferenceKey, to _: ReferenceKey) {}

    public func knockDownCombatTarget(
        _: ReferenceKey, from _: SIMD3<Float>, magnitude _: Float, staggerMult _: Float
    ) {}

    public func combatIgnoresFriendlyHits(_: ReferenceKey) -> Bool {
        false
    }

    public func combatIsTeammate(_: ReferenceKey) -> Bool {
        false
    }

    public func combatMorality(of _: ReferenceKey) -> Float {
        0
    }

    public func combatCrimeStanding(
        of _: ReferenceKey, judgedBy _: ReferenceKey
    ) -> CombatCrimeStanding {
        .clean
    }

    public func combatIsGuard(_: ReferenceKey) -> Bool {
        false
    }

    public func combatAttacksPlayerOnSightForCrimes(_: ReferenceKey) -> Bool {
        false
    }

    public func damageCombatDestructible(_: ReferenceKey, amount _: Float) {}

    /// One caster and one target: no NPC fights another.
    public func combatReaction(of _: ReferenceKey, toward _: ReferenceKey) -> ActorReaction? {
        nil
    }

    public func combatIsHostile(_: ReferenceKey, toward _: ReferenceKey) -> Bool {
        false
    }

    /// A world that runs no NPC graphs writes nothing, and its graphs never hold a draw.
    public func writeCombatActorVariable(
        _: BehaviorVariableValue, named _: String, on _: ReferenceKey
    ) {}

    public func combatGraphTook(_: String, on _: ReferenceKey) -> Bool? {
        nil
    }

    public func combatDrawClip(
        of _: ReferenceKey, isSheathing _: Bool, after _: String?
    ) -> WeaponDrawClip {
        .missing
    }

    public func combatPackageWeaponDrawnActors() -> Set<ReferenceKey> {
        []
    }

    public func combatIsInKillMove(_: ReferenceKey) -> Bool {
        false
    }

    public func combatUsesFurniture(_: ReferenceKey) -> Bool {
        false
    }

    public func combatLeftHandItem(of _: ReferenceKey) -> CombatHandType? {
        nil
    }

    /// The hands are always ready to cast.
    public func combatActorVariable(
        named name: String, on _: ReferenceKey
    ) -> BehaviorVariableValue? {
        [CombatGraphNames.leftCastReady, CombatGraphNames.rightCastReady].contains(name)
            ? .bool(true) : nil
    }

    public func combatGraphIsAttackReady(_: ReferenceKey) -> Bool? {
        nil
    }

    public func combatLineIsClear(_: CombatFireLine) -> Bool {
        true
    }

    public func fireCombatArrow(_: CombatArrowShot) -> Bool {
        false
    }

    public func combatAttackDisease(of _: ReferenceKey, event _: String) -> ReferenceKey? {
        nil
    }

    public func combatDiseaseResist(of _: ReferenceKey) -> Float? {
        nil
    }

    public func contractCombatDisease(_: ReferenceKey, on _: ReferenceKey) -> Bool {
        false
    }

    public var combatPlayer: MeleeAttacker {
        MeleeAttacker(key: .player, feet: playerFeet, facing: 0)
    }

    public func sayCombatWarning(by _: ReferenceKey, to _: ReferenceKey) {}

    public func combatReaction(toPlayerOf _: ReferenceKey) -> ActorReaction? {
        nil
    }

    public func combatActors() -> [CombatActorObservation] {
        [CombatActorObservation(
            key: Self.caster, feet: casterFeet, heading: casterHeading, isDead: casterIsDead,
            name: "Caster"
        )]
    }

    public func turnCombatActor(_ key: ReferenceKey, toward point: SIMD3<Float>) {
        let offset = point - casterFeet
        guard key == Self.caster, offset.x != 0 || offset.y != 0 else { return }
        casterHeading = CombatActorObservation.heading(fromYaw: atan2(offset.y, offset.x))
    }

    public func combatHostility(of key: ReferenceKey) -> ActorHostility {
        hostility[key] ?? .neutral
    }

    @discardableResult
    public func setCombatHostility(_ value: ActorHostility, on key: ReferenceKey) -> Bool {
        guard hostility[key] != value else { return false }
        hostility[key] = value
        return true
    }

    @discardableResult
    public func applyCombatDamage(_ amount: Float, to key: ReferenceKey) -> Bool {
        guard amount > 0 else { return false }
        values.damage(.health, by: amount, on: holder(for: key))
        return true
    }

    public func combatBlock(of key: ReferenceKey) -> MeleeBlockKind? {
        combat.blockKind(of: key)
    }

    public func combatAwareness(
        of observer: ReferenceKey, toward target: ReferenceKey
    ) -> CombatAwareness {
        .detected(at: playerFeet)
    }

    public func combatHealthFraction(of key: ReferenceKey) -> Float {
        1
    }

    public func combatWeapon(of key: ReferenceKey) -> MeleeWeaponProfile {
        .unarmed
    }

    /// Every fighter can use its bare hands.
    public func combatEquipment(of _: ReferenceKey) -> CombatEquipmentFacts {
        var facts = CombatEquipmentFacts()
        facts.unarmed = CombatCarriedWeapon(
            item: FormID(0x1F4), profile: .unarmed, flags: [], isEquipped: false
        )
        return facts
    }

    /// The style of a bold mage, so that a cast follows soon after each roll.
    public func combatStyle(of _: ReferenceKey) -> CombatStyleTuning? {
        var style = CombatStyleTuning.neutral
        style.offensiveMultiplier = 1
        return style
    }

    public var combatMagic: any CombatMagicWorld {
        Magic(chain: self)
    }

    public func holdCombatSet(_ set: CombatHeldSet, on _: ReferenceKey) -> Bool {
        for hand in SpellHand.allCases {
            guard let spell = set.spells[hand] else {
                spellbook.unequip(hand, on: casterHolder)
                continue
            }
            guard (try? spellbook.equip(spell, in: hand, on: casterHolder)) != nil
            else { return false }
        }
        return true
    }

    public func lookCombatActor(_: ReferenceKey, at _: ReferenceKey?, seconds _: Float?) {}

    public func combatAimPoint(
        of _: CombatActorObservation, at _: SIMD3<Float>, velocity _: SIMD3<Float>
    ) -> SIMD3<Float>? {
        nil
    }

    @discardableResult
    public func moveCombatActor(_ key: ReferenceKey, to point: SIMD3<Float>) -> Bool {
        true
    }

    public func stopCombatMovement(of key: ReferenceKey) {}

    public func resumeCombatPackage(for key: ReferenceKey) {
        resumedPackages.append(key)
    }

    @discardableResult
    public func raiseCombatEvent(_ name: String, on target: ReferenceKey?) -> Bool {
        false
    }

    public func writeCombatVariable(_ value: BehaviorVariableValue, named name: String) {}

    @discardableResult
    public func playCombatClip(_ clip: CombatActorClip, on key: ReferenceKey) -> Bool {
        false
    }

    public var combatTransients: CombatTransientCounts {
        .none
    }

    @discardableResult
    public func trimCombatTransients(to limits: CombatTransientLimits) -> CombatTransientCounts {
        .none
    }

    public func despawnCombatTransients() {}

    public func setCombatMusicActive(_ active: Bool) {}

    /// The holder behind a key: the player is the player, and everybody else is
    /// the one caster this chain has.
    public func holder(for key: ReferenceKey) -> ActorValueHolder {
        key == .player ? .player : casterHolder
    }
}

// MARK: - The cast

extension CombatCastingChain: CasterWorld {
    public var castingGameDay: Int32 {
        0
    }

    public func applyCastEffects(
        _ entries: [MagicItemEffect],
        origin: (plugin: String, source: ActiveEffectSource),
        caster: ReferenceKey,
        on target: ActorValueHolder
    ) -> Int {
        let (pluginName, source) = origin
        return effects.apply(
            entries, fromPlugin: pluginName, source: source, caster: caster, on: target
        ).count
    }

    /// Lands what the cast fired at its target. The flight is not simulated:
    /// `ProjectileSpellTests` covers it. Launch and landing are both recorded.
    @discardableResult
    public func fireSpellProjectile(_ payload: SpellPayload) -> Bool {
        firedProjectiles.append(payload)
        let aim = aimedSpellTarget(within: 0, for: payload.caster)
        let targets = SpellHitTargeting.targets(
            of: payload,
            landing: (aim.position, aim.target),
            candidates: aim.candidates,
            excluding: payload.caster
        )
        guard !targets.isEmpty else { return true }
        applySpellHit(SpellHit(payload: payload, targets: targets))
        return true
    }

    /// The caster's aim ray reaches the player, which is what a fight of one
    /// NPC against one player means. The position is the player's feet, so an
    /// area entry measures its radius from where the player is standing.
    public var playerHoldsSomething: Bool {
        false
    }

    public func touchTarget(of _: ReferenceKey) -> ReferenceKey? {
        nil
    }

    public func aimedSpellTarget(within range: Float, for caster: ReferenceKey) -> SpellAim {
        SpellAim(
            target: .player,
            position: playerFeet,
            candidates: [MeleeTarget(key: .player, feet: playerFeet, capsule: .standard)]
        )
    }

    @discardableResult
    public func applySpellHit(_ hit: SpellHit) -> SpellHitReport {
        spellHits.append(hit)
        var holders: [ReferenceKey: ActorValueHolder] = [:]
        for target in hit.targets {
            holders[target.key] = holder(for: target.key)
        }
        let report = SpellHitApplication.apply(hit, holders: holders, using: &effects)
        spellHitReports.append(report)
        return report
    }
}

// MARK: - The magic of the fight

extension CombatCastingChain {
    /// The one caster's spells, rated and cast by the real spellbook and caster runtime.
    struct Magic: CombatMagicWorld {
        let chain: CombatCastingChain

        private var holder: ActorValueHolder {
            chain.casterHolder
        }

        func facts(of key: ReferenceKey, against _: ReferenceKey) -> CombatMagicFacts {
            var facts = CombatMagicFacts()
            guard let caster = caster(of: key) else { return facts }
            facts.magicka = caster.magicka
            facts.magickaMaximum = caster.magickaMaximum
            facts.items = chain.spellbook.knownSpells(of: holder)
                .filter { $0.spellType == .spell }
                .compactMap { item($0, readied: caster.readied) }
            return facts
        }

        private func item(
            _ spell: ResolvedSpell, readied: [SpellHand: ReferenceKey]
        ) -> CombatMagicItem? {
            let source = NPCMagicSource(origin: .spell, spell: spell)
            guard let rating = NPCSpellRating.rating(of: source, against: .init())
            else { return nil }
            var item = CombatMagicItem(
                item: .spell(spell.key), spell: spell.key, slots: .eitherHand, use: rating.use,
                rating: rating.score
            )
            item.cost = Float(spell.cost.cost)
            item.targetsSelf = source.delivery == .selfTarget
            item.needsAim = source.delivery == .aimed || source.delivery == .targetActor
            item.range = item.needsAim ? CombatMagicRange.placed : nil
            item.isConcentration = source.castingType == .concentration
            item.chargeSeconds = source.chargeSeconds
            for (hand, held) in readied where held == spell.key {
                item.heldIn.formUnion(CombatEquipmentSlots(hand))
            }
            return item
        }

        func caster(of key: ReferenceKey) -> CombatCaster? {
            guard key == CombatCastingChain.caster else { return nil }
            var caster = CombatCaster()
            caster.magicka = chain.casterMagicka
            caster.magickaMaximum = chain.values.maximums(of: holder).magicka
            let book = chain.spellbook.state(of: holder)
            for hand in SpellHand.allCases {
                caster.phases[hand] = chain.caster.phase(of: hand, on: key)
                caster.readied[hand] = book.spell(in: hand)
            }
            return caster
        }

        func begin(in hand: SpellHand, dual: Bool, by _: ReferenceKey) -> Bool {
            let outcome = dual
                ? chain.caster.beginDual(on: holder) : chain.caster.begin(hand, on: holder)
            chain.castsBegun += outcome.failure == nil ? 1 : 0
            return outcome.failure == nil
        }

        func release(in hand: SpellHand, by _: ReferenceKey) -> Bool {
            chain.caster.release(hand, on: holder).isFinished
        }

        func stop(in hand: SpellHand, by _: ReferenceKey, losesPayment: Bool) {
            chain.caster.cancel(hand, on: holder, losesPayment: losesPayment)
        }

        func shout(_: ReferenceKey, by _: ReferenceKey) -> Bool {
            false
        }

        func drink(_: FormID, by _: ReferenceKey) -> Bool {
            false
        }
    }
}
