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

    /// Off the navmesh the first path is the only one until the advance fails.
    @Test func aFighterOffTheNavmeshAsksOnlyOnceAnAdvance() {
        func requests(offNavmesh: Bool) -> Int {
            let (runtime, world) = Self.cutOff(carriesBow: false)
            world.offNavmesh = offNavmesh ? [Fixture.opponent] : []
            Fixture.run(runtime, seconds: 0.9)
            return world.moveRequests.count
        }
        #expect(requests(offNavmesh: true) == 1)
        #expect(requests(offNavmesh: false) > 1)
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

    /// Equal is out, but a weapon whose least reach is at the mark or past it stays in.
    @Test func aWeaponThatWorksOnlyPastTheMarkStaysIn() {
        typealias Mark = CombatUnreachableMark
        #expect(Mark.isOutOfRange(reach: 200, distance: 150))
        #expect(!Mark.isOutOfRange(reach: 201, distance: 150))
        #expect(Mark.isOutOfRange(minimum: 149, reach: 200, distance: 150))
        #expect(!Mark.isOutOfRange(minimum: 150, reach: 200, distance: 150))
        #expect(!Mark.isOutOfRange(minimum: 256, reach: 4096, distance: 150))
    }

    @Test func aSpellMustReachPastTheMark() {
        typealias Machine = CombatBehaviorFixture
        var inputs = Machine.inputs(
            distance: 300, casting: Machine.casting(magicka: 100, [Machine.flames])
        )
        inputs.unreachableDistance = 449
        #expect(inputs.castableSpell(settings: Machine.settings) == Machine.flames)
        inputs.unreachableDistance = 450
        #expect(inputs.castableSpell(settings: Machine.settings) == nil)
    }
}
