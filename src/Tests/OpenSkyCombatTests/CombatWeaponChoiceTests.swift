// An NPC fighter's weapon by distance: its melee weapon close in, its bow far out.

@testable import OpenSkyActorsInterface
import OpenSkyBehavior
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import simd
import Testing

@MainActor
struct CombatWeaponChoiceTests {
    private typealias Fixture = CombatLoopFixture
    private static let dagger = FormID(0x1001)
    private static let bow = FormID(0x1002)

    private static func carried(daggerHeld: Bool = true) -> [CombatCarriedWeapon] {
        [
            CombatCarriedWeapon(
                item: dagger,
                profile: MeleeWeaponProfile(damage: 4, reach: 0.7, speed: 1.3, handType: .dagger),
                flags: [], isEquipped: daggerHeld
            ),
            CombatCarriedWeapon(
                item: bow,
                profile: MeleeWeaponProfile(damage: 7, reach: 1, speed: 1, handType: .bow),
                flags: [], isEquipped: !daggerHeld
            )
        ]
    }

    /// The missile style weighs a bow 3.2 and a melee weapon 0.83.
    private static var missileStyle: CombatStyleTuning {
        var style = CombatStyleTuning(
            offensiveMultiplier: 0.34, defensiveMultiplier: 0.24,
            meleeScoreMultiplier: 0.83, magicScoreMultiplier: 1
        )
        style.rangedScoreMultiplier = 3.2
        return style
    }

    @Test func aBowCountsAFifthOfItsSpeedAndAMarkedWeaponScoresNothing() {
        let style = Self.missileStyle
        let weapons = Self.carried()
        #expect(abs(CombatEquipmentList.score(of: weapons[0], style: style) - 4.316) < 0.001)
        #expect(abs(CombatEquipmentList.score(of: weapons[1], style: style) - 4.48) < 0.001)
        let kept = CombatCarriedWeapon(
            item: Self.dagger, profile: weapons[0].profile,
            flags: [.notUsedInNormalCombat, .boundWeapon], isEquipped: false
        )
        #expect(CombatEquipmentList.score(of: kept, style: style) == 0)
        let bound = CombatCarriedWeapon(
            item: Self.dagger, profile: weapons[0].profile, flags: .boundWeapon, isEquipped: false
        )
        #expect(CombatEquipmentList.score(of: bound, style: style) > 100_000)
    }

    @Test func theClockChoosesAtOnceThenEverySecondAndHoldsAChangedHandFiveSeconds() {
        var clock = CombatWeaponClock()
        func chooses(after seconds: Float) -> Bool {
            clock.advance(by: seconds)
        }
        #expect(chooses(after: 0.1))
        #expect(clock.freeHands == .bothHands)
        clock.noteChange(of: .leftHand)
        #expect(!chooses(after: 0.5))
        #expect(clock.freeHands == .rightHand)
        clock.noteChange(of: .rightHand)
        #expect(chooses(after: 0.5))
        #expect(clock.freeHands.isEmpty)
        #expect(chooses(after: 4))
        #expect(clock.freeHands == .leftHand, "the left hand changed half a second earlier")
        #expect(chooses(after: 1))
        #expect(clock.freeHands == .bothHands)
    }

    /// A shield joins the sword in the first choice; the bow later takes both hands.
    @Test func aSwordsmanTakesItsShieldInTheOtherHand() {
        let (runtime, world) = Fixture.session()
        let sword = CombatCarriedWeapon(
            item: Self.dagger,
            profile: MeleeWeaponProfile(damage: 7, reach: 1, speed: 1, handType: .sword),
            flags: [], isEquipped: true
        )
        let shield = FormID(0x1003)
        var facts = CombatEquipmentFacts(
            weapons: [sword],
            shields: [CombatCarriedShield(item: shield, armourRating: 2000, isEquipped: false)]
        )
        facts.blockSkill = 15
        world.equipment[Fixture.opponent] = facts
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 3)
        #expect(world.heldSets == [CombatHeldSet(right: Self.dagger, left: shield)])
    }

    /// A world that refuses the change is asked again only after the hold time.
    @Test func aRefusedChangeWaitsForTheHoldTime() {
        let (runtime, world) = Fixture.session(feet: SIMD3(2000, 0, 0))
        world.styles[Fixture.opponent] = Self.missileStyle
        world.carriedWeapons[Fixture.opponent] = Self.carried()
        world.refusesHeldSets = true
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 4)
        #expect(world.heldSets.count == 1)
    }

    /// Far from the start, the bow is equipped before the first draw.
    @Test func aFarArcherDrawsItsBowAtOnce() {
        let (runtime, world) = Fixture.session(feet: SIMD3(2000, 0, 0))
        world.styles[Fixture.opponent] = Self.missileStyle
        world.carriedWeapons[Fixture.opponent] = Self.carried()
        world.weapons[Fixture.opponent] = Self.carried()[0].profile
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 2)
        #expect(world.weaponEquips.map(\.item) == [Self.bow])
        #expect(runtime.drawState(of: Fixture.opponent) == .drawn)
        #expect(world.actorVariables[Fixture.opponent]?[CombatGraphNames.rightHandType]
            == CombatHandType.bow.graphValue)
    }

    /// The dagger is not put away: the graph changes to the bow with the weapon out.
    @Test func aTargetThatBacksOffMakesTheArcherSwapToItsBow() {
        let (runtime, world) = Fixture.session()
        world.styles[Fixture.opponent] = Self.missileStyle
        world.carriedWeapons[Fixture.opponent] = Self.carried()
        world.weapons[Fixture.opponent] = Self.carried()[0].profile
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 2)
        #expect(runtime.drawState(of: Fixture.opponent) == .drawn)
        #expect(world.weaponEquips.isEmpty)
        world.actors = [CombatActorObservation(
            key: Fixture.opponent, feet: SIMD3(2000, 0, 0), name: "Opponent"
        )]
        Fixture.run(runtime, seconds: 4)
        #expect(world.weaponEquips.map(\.item) == [Self.bow])
        #expect(runtime.drawState(of: Fixture.opponent) == .drawn)
        let names = world.actorEvents.filter { $0.key == Fixture.opponent }.map(\.name)
            .filter {
                [
                    CombatGraphNames.weapEquip, CombatGraphNames.unequip,
                    FakeCombatWorld.equipChangeEvent
                ].contains($0)
            }
        #expect(names == [CombatGraphNames.weapEquip, FakeCombatWorld.equipChangeEvent])
        #expect(world.actorVariables[Fixture.opponent]?[CombatGraphNames.rightHandType]
            == CombatHandType.bow.graphValue)
    }

    /// A stagger or a recoil holds a change of equipment back until it ends.
    @Test func aFighterWaitsWhileItsGraphForbidsAnEquip() {
        let (runtime, world) = Fixture.session(feet: SIMD3(2000, 0, 0))
        world.styles[Fixture.opponent] = Self.missileStyle
        world.carriedWeapons[Fixture.opponent] = Self.carried()
        world.weapons[Fixture.opponent] = Self.carried()[0].profile
        world.writeCombatActorVariable(
            .bool(false), named: CombatGraphNames.isEquipAllowed, on: Fixture.opponent
        )
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 2)
        #expect(world.weaponEquips.isEmpty)
        world.writeCombatActorVariable(
            .bool(true), named: CombatGraphNames.isEquipAllowed, on: Fixture.opponent
        )
        Fixture.run(runtime, seconds: 4)
        #expect(world.weaponEquips.map(\.item) == [Self.bow])
    }

    @Test func aCloseFighterKeepsItsDagger() {
        let (runtime, world) = Fixture.session()
        world.styles[Fixture.opponent] = Self.missileStyle
        world.carriedWeapons[Fixture.opponent] = Self.carried()
        Fixture.engage(runtime, world)
        Fixture.run(runtime, seconds: 3)
        #expect(world.weaponEquips.isEmpty)
        runtime.setHostility(.neutral, on: Fixture.opponent)
        Fixture.run(runtime, seconds: 2)
        #expect(runtime.weaponChoices[Fixture.opponent] == nil)
    }
}
