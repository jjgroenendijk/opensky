// The melee runtime end to end: a hit-frame event drives a sweep that hits a
// target capsule, damage matches WEAP data, blocking reduces it, and a sweep
// through two targets hits each once. The graph is stood in for by the event
// names it would fire; `MeleeCombatRealDataTests` uses the vanilla graph.

@testable import OpenSkyActorsInterface
@testable import OpenSkyAudio
@testable import OpenSkyBehavior
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import simd
import Testing

@MainActor
struct MeleeCombatRuntimeTests {
    @Test func aHitFrameSweepsAndDamagesTheTargetByTheWeaponsBaseDamage() {
        let world = FakeMeleeWorld()
        world.targets = [MeleeTarget(key: .generated(1), feet: SIMD3(80, 0, 0))]
        let runtime = Self.runtime(world: world, damage: 24)

        Self.drawAndSwing(runtime)

        #expect(runtime.hitCount == 1)
        #expect(runtime.swingCount == 1)
        #expect(world.damage == [.generated(1): 24])
        #expect(runtime.trace.last?.damage.applied == 24)
    }

    /// A plain swing strikes the nearest actor; a sweep strikes each once.
    @Test func aSweepThroughTwoOverlappingTargetsHitsEachOnce() {
        for sweeps in [false, true] {
            let world = FakeMeleeWorld()
            world.sweeps = sweeps
            world.targets = [
                MeleeTarget(key: .generated(1), feet: SIMD3(80, 0, 0)),
                MeleeTarget(key: .generated(2), feet: SIMD3(96, 0, 0))
            ]
            let runtime = Self.runtime(world: world, damage: 10)

            Self.drawAndSwing(runtime)

            let expected: [ReferenceKey: Float] = sweeps
                ? [.generated(1): 10, .generated(2): 10] : [.generated(1): 10]
            #expect(runtime.hitCount == expected.count)
            #expect(world.damage == expected)
        }
    }

    @Test func twoHitFramesInOneSwingStillLandOneHitPerTarget() {
        let world = FakeMeleeWorld()
        world.targets = [MeleeTarget(key: .generated(1), feet: SIMD3(80, 0, 0))]
        let runtime = Self.runtime(world: world, damage: 10)

        runtime.handleGraphEvents(Self.drawEvents)
        runtime.acceptFrame(MeleeIntent(attack: true))
        // The census shows `2_HitFrame` beside `HitFrame`; a graph that fires
        // the contact annotation twice must not land two hits. Two guards stop
        // it and this pins both: the phase guard refuses a second contact from
        // a swing already in `contact`, and the once-per-swing set would refuse
        // the target even if the phase let it through.
        runtime.handleGraphEvents([
            CombatGraphNames.attackStart,
            CombatGraphNames.hitFrame,
            CombatGraphNames.hitFrame
        ])

        #expect(runtime.swingCount == 1)
        #expect(runtime.hitCount == 1)
    }

    @Test func theNextSwingCanHitTheSameTargetAgain() {
        let world = FakeMeleeWorld()
        world.targets = [MeleeTarget(key: .generated(1), feet: SIMD3(80, 0, 0))]
        let runtime = Self.runtime(world: world, damage: 10)

        Self.drawAndSwing(runtime)
        runtime.handleGraphEvents([CombatGraphNames.attackStop])
        Self.swing(runtime)

        #expect(runtime.hitCount == 2)
        #expect(world.damage == [.generated(1): 20])
    }

    @Test func blockingReducesTheDamageByThePinnedFormula() {
        let world = FakeMeleeWorld()
        world.targets = [MeleeTarget(key: .player, feet: SIMD3(80, 0, 0))]
        world.blocks = [.player: .weapon]
        let runtime = Self.runtime(world: world, damage: 10, attacker: .generated(7))

        Self.drawAndSwing(runtime)

        // 0.3 + 0.2 * 10 * (1 + 15 * 2 / 100) / 100 = 0.326
        let applied = world.damage[.player] ?? 0
        #expect(abs(applied - 10 * (1 - 0.326)) < 0.001)
        #expect(runtime.trace.last?.damage.wasBlocked == true)
        #expect(world.poisonHits.map(\.target) == [.player], "a blocked swing still poisons")
    }

    @Test func aSwingWithTheWeaponSheathedResolvesNothing() {
        let world = FakeMeleeWorld()
        world.targets = [MeleeTarget(key: .generated(1), feet: SIMD3(80, 0, 0))]
        let runtime = Self.runtime(world: world, damage: 10)

        runtime.acceptFrame(MeleeIntent(attack: true))

        #expect(world.raised.contains(CombatGraphNames.attackStart) == false)
        #expect(runtime.hitCount == 0)
    }

    @Test func theDrawToggleRaisesTheCensusNamedEventInBothDirections() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)

        // Two events per request, in this order: the intent the
        // player expressed, then the equip event `0_master.hkx` transitions on.
        runtime.acceptFrame(MeleeIntent(toggleWeaponDrawn: true))
        #expect(
            world.raised.suffix(2)
                == [CombatGraphNames.weaponDraw, CombatGraphNames.weapEquip]
        )

        runtime.handleGraphEvents(Self.drawEvents)
        runtime.acceptFrame(MeleeIntent(toggleWeaponDrawn: true))
        #expect(
            world.raised.suffix(2)
                == [CombatGraphNames.weaponSheathe, CombatGraphNames.unequip]
        )
    }

    @Test func drawingASpellRaisesTheMagicEquipInsteadOfTheWeaponOne() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)
        runtime.weapon = MeleeWeaponProfile(damage: 10, reach: 1, handType: .spell)

        runtime.acceptFrame(MeleeIntent(toggleWeaponDrawn: true))

        #expect(world.raised.contains(CombatGraphNames.magicEquip))
        #expect(!world.raised.contains(CombatGraphNames.weapEquip))
    }

    @Test func aDrawnSpellSheathesOnTheNextToggle() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)
        runtime.weapon = MeleeWeaponProfile(damage: 10, reach: 1, handType: .spell)
        runtime.acceptFrame(MeleeIntent(toggleWeaponDrawn: true))
        runtime.handleGraphEvents([CombatGraphNames.weaponDraw, CombatGraphNames.magicEquipOut])
        #expect(runtime.state.drawState == .drawn)

        runtime.acceptFrame(MeleeIntent(toggleWeaponDrawn: true))
        #expect(world.raised.suffix(2) == [
            CombatGraphNames.weaponSheathe,
            CombatGraphNames.unequip
        ])
        runtime.handleGraphEvents([CombatGraphNames.magicUnequipOut])
        #expect(runtime.state.drawState == .sheathed)
    }

    /// The magic state ignores `WeapEquip`, so a sword that replaces a drawn spell
    /// sheathes the spell, then draws the sword.
    @Test func aWeaponThatReplacesADrawnSpellSheathesThenDraws() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)
        runtime.weapon = MeleeWeaponProfile(damage: 10, reach: 1, handType: .spell)
        runtime.acceptFrame(MeleeIntent(toggleWeaponDrawn: true))
        runtime.handleGraphEvents([CombatGraphNames.weaponDraw, CombatGraphNames.magicEquipOut])

        runtime.weapon = MeleeWeaponProfile(damage: 10, reach: 1, handType: .sword)
        runtime.acceptFrame(MeleeIntent())
        #expect(world.raised.suffix(2) == [
            CombatGraphNames.weaponSheathe,
            CombatGraphNames.unequip
        ])
        runtime.acceptFrame(MeleeIntent())
        #expect(world.raised.last == CombatGraphNames.unequip)
        // The type variables take the sword's number at the equip change.
        #expect(world.variables[CombatGraphNames.rightHandType] == .int(1))
        #expect(runtime.heldRightHand == .spell)

        runtime.handleGraphEvents([
            CombatGraphNames.weaponSheathe,
            CombatGraphNames.magicUnequipOut
        ])
        runtime.acceptFrame(MeleeIntent())
        #expect(world.raised.suffix(2) == [CombatGraphNames.weaponDraw, CombatGraphNames.weapEquip])
        #expect(world.variables[CombatGraphNames.rightHandType] == .int(1))
    }

    /// The readied machine picks the bow stance only as it enters.
    @Test func aBowThatReplacesADrawnSwordSheathesThenDraws() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)
        runtime.acceptFrame(MeleeIntent(toggleWeaponDrawn: true))
        runtime.handleGraphEvents(Self.drawEvents)

        runtime.weapon = MeleeWeaponProfile(damage: 10, reach: 1, handType: .bow)
        runtime.acceptFrame(MeleeIntent())
        #expect(world.raised.suffix(2) == [
            CombatGraphNames.weaponSheathe,
            CombatGraphNames.unequip
        ])

        // The weapon reaches its sheath before the clip ends; a draw now
        // would cancel the sheathe in the graph.
        runtime.handleGraphEvents([CombatGraphNames.beginWeaponSheathe])
        runtime.acceptFrame(MeleeIntent())
        #expect(world.raised.last == CombatGraphNames.unequip)

        runtime.handleGraphEvents([CombatGraphNames.unequipOut])
        runtime.acceptFrame(MeleeIntent())
        #expect(world.raised.suffix(2) == [CombatGraphNames.weaponDraw, CombatGraphNames.weapEquip])
    }

    @Test func bothHandTypesArePublishedToTheGraphVariables() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)
        runtime.weapon = MeleeWeaponProfile(damage: 10, reach: 1, handType: .mace)
        runtime.offHand = .shield

        runtime.acceptFrame(MeleeIntent())

        #expect(world.variables[CombatGraphNames.rightHandType] == .int(4))
        #expect(world.variables[CombatGraphNames.leftHandType] == .int(10))
    }

    @Test func theHandTypesAreWrittenBeforeTheEquipEventIsRaised() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)
        runtime.weapon = MeleeWeaponProfile(damage: 10, reach: 1, handType: .bow)

        runtime.acceptFrame(MeleeIntent(toggleWeaponDrawn: true))

        // The graph selects the equip clip off `iRightHandType` when it acts on
        // `WeapEquip`, so a frame that equips and draws at once must write the
        // number first or the previous weapon's clip plays.
        #expect(world.writesBeforeFirstRaise.contains(CombatGraphNames.rightHandType))
    }

    @Test func blockRaisesOnItsEdgesOnly() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)

        runtime.acceptFrame(MeleeIntent(block: true))
        runtime.acceptFrame(MeleeIntent(block: true))
        runtime.acceptFrame(MeleeIntent(block: false))

        let blockEvents = world.raised.filter {
            $0 == CombatGraphNames.blockStart || $0 == CombatGraphNames.blockStop
        }
        #expect(blockEvents == [CombatGraphNames.blockStart, CombatGraphNames.blockStop])
    }

    @Test func aStaggeringWeaponRaisesStaggerOnTheTargetsGraph() {
        let world = FakeMeleeWorld()
        world.targets = [MeleeTarget(key: .player, feet: SIMD3(80, 0, 0))]
        // The attacker must not be `.player`, which is `.generated(0)`: a
        // swing never hits its own owner.
        let runtime = Self.runtime(
            world: world, damage: 10, stagger: 0.75, attacker: .generated(7)
        )

        Self.drawAndSwing(runtime)

        #expect(world.raisedOnTarget[.player]?.contains(CombatGraphNames.staggerStart) == true)
        // Weapon stagger 0.75, attack stagger 1, mass 1.
        #expect(world.variables[CombatGraphNames.staggerMagnitude] == .real(0.75))
        #expect(runtime.trace.last?.staggered == true)
    }

    @Test func aWeaponWithNoStaggerDoesNotRaiseOne() {
        let world = FakeMeleeWorld()
        world.targets = [MeleeTarget(key: .generated(1), feet: SIMD3(80, 0, 0))]
        let runtime = Self.runtime(world: world, damage: 10, stagger: 0)

        Self.drawAndSwing(runtime)

        #expect(runtime.trace.last?.staggered == false)
    }

    @Test func attackStateIsPublishedToTheGraphVariables() {
        let world = FakeMeleeWorld()
        let runtime = Self.runtime(world: world, damage: 10)

        runtime.handleGraphEvents(Self.drawEvents)
        runtime.handleGraphEvents([CombatGraphNames.attackStart])
        #expect(world.variables[CombatGraphNames.isAttacking] == .bool(true))

        runtime.handleGraphEvents([CombatGraphNames.attackStop])
        #expect(world.variables[CombatGraphNames.isAttacking] == .bool(false))
    }

    @Test func aBashReportsTheBashAttackState() {
        let runtime = Self.runtime(world: FakeMeleeWorld(), damage: 10)
        runtime.handleGraphEvents(Self.drawEvents)
        runtime.handleGraphEvents([CombatGraphNames.attackStart])
        #expect(runtime.actionFacts.attackState != .bash)

        runtime.strikeKind = .bash
        #expect(runtime.actionFacts.attackState == .bash)
    }

    @Test func resetForgetsTheSwingAndTheTrace() {
        let world = FakeMeleeWorld()
        world.targets = [MeleeTarget(key: .generated(1), feet: SIMD3(80, 0, 0))]
        let runtime = Self.runtime(world: world, damage: 10)
        Self.drawAndSwing(runtime)

        runtime.reset()

        #expect(runtime.trace.isEmpty)
        #expect(runtime.hitCount == 0)
        #expect(runtime.state.drawState == .sheathed)
    }

    // MARK: - Fixture

    /// Draw, then one full swing.
    static let drawEvents = [
        CombatGraphNames.weaponDraw,
        CombatGraphNames.beginWeaponDraw
    ]

    static func runtime(
        world: FakeMeleeWorld,
        damage: Float,
        stagger: Float = 0,
        attacker: ReferenceKey = .generated(0)
    ) -> MeleeCombatRuntime {
        world.attacker = MeleeAttacker(key: attacker, feet: SIMD3<Float>(), facing: 0)
        let runtime = MeleeCombatRuntime(settings: .synthetic, world: world)
        runtime.weapon = MeleeWeaponProfile(damage: damage, reach: 1, stagger: stagger)
        runtime.staggers.attackChance = 100
        return runtime
    }

    static func drawAndSwing(_ runtime: MeleeCombatRuntime) {
        runtime.handleGraphEvents(drawEvents)
        swing(runtime)
    }

    static func swing(_ runtime: MeleeCombatRuntime) {
        runtime.acceptFrame(MeleeIntent(attack: true))
        runtime.handleGraphEvents([
            CombatGraphNames.attackStart,
            CombatGraphNames.preHitFrame,
            CombatGraphNames.hitFrame
        ])
    }
}

extension MeleeCombatRuntimeTests {
    @Test func anUnblockedHitWithoutImpactDataPlaysTheDefaultBloodSetOfAMod() throws {
        let world = FakeMeleeWorld()
        world.targets = [MeleeTarget(key: .generated(1), feet: SIMD3(80, 0, 0))]
        world.blockGear = MeleeBlockGear(wearsShield: false, weaponMaterial: FormID(0x10))
        let runtime = Self.runtime(world: world, damage: 20)
        Self.drawAndSwing(runtime)
        #expect(world.impacts.isEmpty, "no plugin of the game has the default set")
        runtime.impacts = try Self.defaultBloodImpacts()
        Self.swing(runtime)
        #expect(world.impacts.map(\.sound) == [FormID(0x501)])
        world.blocks = [.generated(1): .weapon]
        Self.swing(runtime)
        #expect(runtime.trace.last?.damage.wasBlocked == true)
        #expect(world.impacts.count == 1)
    }

    private static func defaultBloodImpacts() throws -> MeleeImpactResolver {
        let impact = try Impact(record: ESMFixture.record("IPCT", formID: 0x300, fields: [
            ("SNAM", ESMFixture.u32(0x501))
        ]))
        let dataSet = ImpactDataSet(
            formID: MeleeImpactResolver.defaultBloodSet, editorID: nil,
            entries: [ImpactDataSet.Entry(material: FormID(1), impact: FormID(0x300))]
        )
        return MeleeImpactResolver(footsteps: FootstepStore(
            sets: [], footsteps: [], impactDataSets: [dataSet], impacts: [impact]
        ))
    }

    /// A world that keeps no charges lets every enchanted hit land.
    @Test func aWorldWithoutChargesAlwaysPaysAnEnchantment() {
        let profile = ItemEnchantmentProfile(
            item: FormID(0x800), enchantment: .plugin(name: "base.esm", objectID: 0x801),
            parts: [], name: "Fiery Sword",
            castingType: .fireAndForget, delivery: .touch, type: .enchantment,
            capacity: 100, costPerUse: 10, wornRestriction: nil
        )
        #expect(FakeMeleeWorld().payWeaponEnchantment(profile, by: .player))
    }
}

@MainActor
struct MeleeStaggerMarkTests {
    /// A stagger mark ends after `fStaggerMaxDuration` when the graph never ends it.
    @Test func theStaggerMarkEndsAfterThreeSeconds() {
        let world = FakeMeleeWorld()
        let runtime = MeleeCombatRuntime(settings: .synthetic, world: world)
        runtime.handleGraphEvents([CombatGraphNames.staggerStart])
        runtime.advanceStagger(by: 2.9)
        #expect(runtime.state.isStaggering)
        runtime.advanceStagger(by: 0.2)
        #expect(!runtime.state.isStaggering)
        runtime.handleGraphEvents([CombatGraphNames.staggerStart])
        runtime.advanceStagger(by: 2.9)
        #expect(runtime.state.isStaggering, "a new stagger starts its own clock")
    }
}
