// The combat shell's calls outside a frame step reach the parts that answer them.

@testable import OpenSkyActorsInterface
import OpenSkyBehavior
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
import OpenSkyProgressionInterface
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct CombatCoordinatorWorldCallsTests {
    private static let guardKey = ReferenceKey.generated(1)

    /// The session's calls outside a frame step reach the parts that answer them.
    @Test func theSessionCallsReachTheirParts() {
        let world = FakeCoordinatorWorld()
        let coordinator = CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
        world.healths[Self.guardKey] = (100, 100)
        #expect(!coordinator.applyHealthDamage(
            0,
            to: Self.guardKey,
            attacker: nil,
            canSever: false
        ))
        #expect(world.damage.isEmpty)
        #expect(coordinator.playerWeapon() == nil)
        coordinator.writeCombatVariable(.bool(true), named: CombatGraphNames.staggerStart)
        #expect(coordinator.projectileShooter.key == .player)
        #expect(!coordinator.isInKillMove(Self.guardKey))
    }
}
