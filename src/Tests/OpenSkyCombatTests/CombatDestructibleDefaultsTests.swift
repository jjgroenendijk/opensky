// The combat world parts pass an object's damage through to the world, and a world
// or a fake that knows no objects damages nothing.

@testable import OpenSkyCombat
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

@MainActor
struct CombatDestructibleDefaultsTests {
    private static let barrel = ReferenceKey.generated(40)

    @Test func aWorldWithoutObjectsTakesNoDamage() {
        let coordinator = CombatCoordinator(
            world: FakeCoordinatorWorld(),
            data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
        coordinator.loopWorld.damageCombatDestructible(Self.barrel, amount: 5)
        coordinator.meleeWorld.damageMeleeDestructible(Self.barrel, amount: 5)
        #expect(!FakeCoordinatorWorld().damageDestructible(Self.barrel, amount: 5, by: nil))
    }

    @Test func aBlastWorldWithoutObjectsDamagesAndPlacesNothing() {
        let world = FakeImpulseWorld()
        #expect(!world.applyDestructionDamage(5, to: Self.barrel, by: nil))
        #expect(!world.placeExplosionObject(ExplosionObjectPlacement(
            base: Self.barrel,
            position: .zero
        )))
    }
}
