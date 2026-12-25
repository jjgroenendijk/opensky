// A player's swing that reaches no actor strikes the wall or the object in view.
// Rules: docs/skyrim/formats/footstep.md#a-melee-weapon-on-a-wall-or-an-object.

@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyPhysics
import simd
import Testing

@MainActor
struct MeleeDestructibleTests {
    private static let foe = ReferenceKey.generated(1)
    private static let barrel = ReferenceKey.generated(9)
    private let world = FakeMeleeWorld()

    private func swing() {
        MeleeCombatRuntimeTests.drawAndSwing(
            MeleeCombatRuntimeTests.runtime(world: world, damage: 24)
        )
    }

    @Test func aSwingThatReachesNobodyDamagesTheObjectInView() {
        world.struckObject = Self.barrel
        swing()
        #expect(world.objectDamage == [Self.barrel: 24])
        #expect(world.damage.isEmpty)
        #expect(world.surfaceSwings.map(\.origin) == [SIMD3(0, 0, 112)])
        #expect(world.surfaceSwings.map(\.direction) == [SIMD3(1, 0, 0)])
        #expect(world.surfaceSwings.map(\.hand) == [.right])
        #expect(world.notedGrips == [world.meleeAttacker.key])
    }

    @Test func aWallTakesNoDamageAndASessionWithoutACameraStrikesNothing() {
        swing()
        #expect(world.surfaceSwings.count == 1)
        #expect(world.objectDamage.isEmpty)
        world.meleeView = nil
        swing()
        #expect(world.surfaceSwings.count == 1)
    }

    @Test func anActorInReachKeepsTheSwingFromTheWallUnlessItIsAGhost() {
        world.targets = [MeleeTarget(key: Self.foe, feet: SIMD3(80, 0, 0))]
        world.struckObject = Self.barrel
        swing()
        #expect(world.damage[Self.foe] == 24)
        #expect(world.surfaceSwings.isEmpty)
        world.ghosts = [Self.foe]
        swing()
        #expect(world.surfaceSwings.count == 1)
        #expect(world.objectDamage == [Self.barrel: 24])
    }
}
