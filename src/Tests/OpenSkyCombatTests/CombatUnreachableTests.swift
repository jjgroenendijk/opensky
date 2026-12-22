// A target no path reaches: the mark a failed advance sets, what counts as out of range
// meanwhile, and the path test that clears it.
// Rules: docs/skyrim/ai/navigation-off-mesh.md#combat-paths.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import simd
import Testing

@MainActor
struct CombatUnreachableTests {
    private typealias Fixture = CombatLoopFixture
    private static let sword = FormID(0x1001)
    private static let bow = FormID(0x1002)
    private static let swordProfile = MeleeWeaponProfile(
        damage: 7, reach: 1, speed: 1, handType: .sword
    )

    /// A fighter with a sword in hand 600 units from the player, whose moves find no path.
    private static func cutOff(
        carriesBow: Bool
    ) -> (runtime: CombatLoopRuntime, world: FakeCombatWorld) {
        let (runtime, world) = Fixture.session(feet: SIMD3(600, 0, 0))
        world.styles[Fixture.opponent] = .neutral
        world.weapons[Fixture.opponent] = swordProfile
        world.carriedWeapons[Fixture.opponent] = [CombatCarriedWeapon(
            item: sword, profile: swordProfile, flags: [], isEquipped: true
        )]
        if carriesBow {
            world.carriedWeapons[Fixture.opponent]?.append(CombatCarriedWeapon(
                item: bow,
                profile: MeleeWeaponProfile(damage: 7, reach: 1, speed: 1, handType: .bow),
                flags: [], isEquipped: false
            ))
        }
        world.movementSucceeds = false
        Fixture.engage(runtime, world)
        return (runtime, world)
    }

    @Test func aFighterWithABowDrawsItOnceItsAdvanceFails() {
        let (runtime, world) = Self.cutOff(carriesBow: true)
        Fixture.run(runtime, seconds: 0.9)
        #expect(runtime.unreachables.isEmpty)
        #expect(world.weaponEquips.isEmpty)
        Fixture.run(runtime, seconds: 4)
        #expect(world.weaponEquips.map(\.item) == [Self.bow])
    }

    @Test func aFighterWithoutOneKeepsItsSwordAndTriesAgain() {
        let (runtime, world) = Self.cutOff(carriesBow: false)
        Fixture.run(runtime, seconds: 2)
        #expect(runtime.unreachables[Fixture.opponent]?.target == .player)
        let asked = world.moveRequests.count
        Fixture.run(runtime, seconds: 4)
        #expect(world.moveRequests.count > asked)
        #expect(world.weaponEquips.isEmpty)
    }

    /// The mark clears only when the tested path ends within both bodies' radii.
    @Test func aPathThatReachesTheTargetClearsTheMark() {
        let (runtime, world) = Self.cutOff(carriesBow: false)
        Fixture.run(runtime, seconds: 2)
        world.movementSucceeds = true
        world.pathEnds[Fixture.opponent] = SIMD3(300, 0, 0)
        Fixture.run(runtime, seconds: 3.1)
        #expect(runtime.unreachableDistance(of: Fixture.opponent, toward: .player) != nil)
        world.pathEnds[Fixture.opponent] = world.player.feet
        Fixture.run(runtime, seconds: 3.1)
        #expect(runtime.unreachables.isEmpty)
    }

    @Test func theTestComesEveryThreeSeconds() {
        var mark = CombatUnreachableMark(target: .player, distance: 141)
        let due = [1, 1.5, 0.5, 2.5, 0.5].map { mark.advance(by: $0) }
        #expect(due == [false, false, true, false, true])
        #expect(CombatUnreachableMark.isReached(.zero, by: SIMD3(40, 0, 0), radii: 40))
        #expect(!CombatUnreachableMark.isReached(.zero, by: SIMD3(41, 0, 0), radii: 40))
        #expect(CombatPathTolerance.distance(radius: 20) == 64)
        #expect(CombatPathTolerance.distance(radius: 90) == 90)
    }

    @Test func aWeaponMustStrikePastTheMark() {
        let held = CombatWeaponOption(
            item: Self.sword, score: 7, minimum: 0, maximum: 397, isEquipped: true, reach: 141
        )
        let bow = CombatWeaponOption(
            item: Self.bow, score: 1.3, minimum: 256, maximum: 4096, isEquipped: false,
            reach: 4096
        )
        let cutOff = CombatWeaponChoice.score(held, distance: 600, radii: 40, unreachable: 141)
        #expect(abs(cutOff - (0.7 * 437 / 600 + 0.1)) < 0.001)
        #expect(CombatWeaponChoice.score(held, distance: 600, radii: 40, unreachable: 140) == 7.1)
        #expect(CombatWeaponChoice.best([held, bow], distance: 600, radii: 40)?.item == Self.sword)
        #expect(CombatWeaponChoice.best(
            [held, bow], distance: 600, radii: 40, unreachable: 141
        )?.item == Self.bow)
    }

    /// Equal is out, but a weapon whose least reach is at the mark or past it stays in.
    @Test func aWeaponThatWorksOnlyPastTheMarkStaysIn() {
        typealias Mark = CombatUnreachableMark
        #expect(Mark.isOutOfRange(reach: 141, distance: 141))
        #expect(!Mark.isOutOfRange(reach: 142, distance: 141))
        #expect(Mark.isOutOfRange(minimum: 140, reach: 141, distance: 141))
        #expect(!Mark.isOutOfRange(minimum: 141, reach: 141, distance: 141))
        #expect(!Mark.isOutOfRange(minimum: 256, reach: 4096, distance: 141))
    }

    @Test func aSpellMustReachPastTheMark() {
        typealias Machine = CombatBehaviorFixture
        var inputs = Machine.inputs(
            distance: 300, casting: Machine.casting(magicka: 100, [Machine.flames])
        )
        inputs.unreachableDistance = 599
        #expect(inputs.castableSpell(settings: Machine.settings) == Machine.flames)
        inputs.unreachableDistance = 600
        #expect(inputs.castableSpell(settings: Machine.settings) == nil)
    }
}
