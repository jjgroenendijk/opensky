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
        #expect(abs(CombatWeaponChoice.baseScore(weapons[0], style: style) - 4.316) < 0.001)
        #expect(abs(CombatWeaponChoice.baseScore(weapons[1], style: style) - 4.48) < 0.001)
        let kept = CombatCarriedWeapon(
            item: Self.dagger, profile: weapons[0].profile,
            flags: [.notUsedInNormalCombat, .boundWeapon], isEquipped: false
        )
        #expect(CombatWeaponChoice.baseScore(kept, style: style) == 0)
        let bound = CombatCarriedWeapon(
            item: Self.dagger, profile: weapons[0].profile, flags: .boundWeapon, isEquipped: false
        )
        #expect(CombatWeaponChoice.baseScore(bound, style: style) > 100_000)
    }

    @Test func theRangeTermsPickTheDaggerCloseAndTheBowFar() {
        let melee = CombatWeaponOption(
            item: Self.dagger, score: 7, minimum: 0, maximum: 400, isEquipped: true
        )
        let ranged = CombatWeaponOption(
            item: Self.bow, score: 1.3, minimum: 256, maximum: 4096, isEquipped: false
        )
        // Close: the bow is too close and keeps a tenth; the held dagger gains 0.1.
        #expect(abs(CombatWeaponChoice.score(ranged, distance: 150, radii: 40) - 0.13) < 0.001)
        #expect(CombatWeaponChoice.score(melee, distance: 150, radii: 40) == 7.1)
        #expect(CombatWeaponChoice.best([melee, ranged], distance: 150, radii: 40)?.item
            == Self.dagger)
        // Far: both double; the dagger is out of reach even with its held slack.
        let far = CombatWeaponChoice.score(melee, distance: 2000, radii: 40)
        #expect(abs(far - (14 * 0.1 * 440 / 2000 + 0.1)) < 0.001)
        #expect(CombatWeaponChoice.score(ranged, distance: 2000, radii: 40) == 2.6)
        #expect(CombatWeaponChoice.best([melee, ranged], distance: 2000, radii: 40)?.item
            == Self.bow)
        // The held weapon keeps its reach 384 units longer.
        #expect(CombatWeaponChoice.score(melee, distance: 800, radii: 40) == 7.1)
    }

    @Test func theClockChoosesAtOnceThenEverySecondAndHoldsAChoiceFiveSeconds() {
        var clock = CombatWeaponClock()
        var due: [Bool] = []
        let steps: [(Float, Bool)] = [
            (0.1, false), (0.5, false), (0.5, true), (1, false), (3.5, false), (1, false)
        ]
        for (seconds, chosen) in steps {
            due.append(clock.advance(by: seconds))
            if chosen {
                clock.held = 0
            }
        }
        #expect(due == [true, false, true, false, false, true])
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

    /// A drawn dagger is put away first; the bow is equipped once it is away, then drawn.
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
        #expect(runtime.weaponChoices[Fixture.opponent]?.pending == nil)
        let names = world.actorEvents.filter { $0.key == Fixture.opponent }.map(\.name)
            .filter { [CombatGraphNames.weapEquip, CombatGraphNames.unequip].contains($0) }
        #expect(names == [
            CombatGraphNames.weapEquip, CombatGraphNames.unequip, CombatGraphNames.weapEquip
        ])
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
