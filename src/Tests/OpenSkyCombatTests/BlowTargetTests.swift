// Whom a blow of a fighting NPC hurts, and what the difficulty makes of it
// (docs/skyrim/combat/loop.md#whom-a-blow-may-harm).

import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import Testing

@MainActor
struct BlowTargetTests {
    private static let mage = ReferenceKey.generated(7)
    private static let farmer = ReferenceKey.generated(8)

    private let world = FakeCoordinatorWorld()

    private func coordinator() -> CombatCoordinator {
        world.actors = [
            CombatActorObservation(key: Self.mage, feet: SIMD3(300, 0, 0)),
            CombatActorObservation(key: Self.farmer, feet: SIMD3(600, 0, 0))
        ]
        return CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
    }

    @Test func aFightersArrowAndBlastSpareABystander() throws {
        let coordinator = coordinator()
        let damage = coordinator.shared.damage
        #expect(damage.applyHealthDamage(5, to: Self.farmer, attacker: Self.mage, kind: .ranged))
        let loop = try #require(coordinator.loop)
        loop.startCombat(Self.mage, with: .player)
        CombatLoopFixture.run(loop, seconds: 0.1)
        #expect(!damage.applyHealthDamage(5, to: Self.farmer, attacker: Self.mage, kind: .ranged))
        #expect(!coordinator.applyHealthDamage(5, to: Self.farmer, attacker: Self.mage))
        #expect(damage.applyHealthDamage(5, to: .player, attacker: Self.mage, kind: .ranged))
        #expect(damage.applyHealthDamage(5, to: Self.farmer, attacker: .player, kind: .ranged))
        #expect(coordinator.applyHealthDamage(5, to: Self.farmer, attacker: nil))
    }

    /// The flag lifts the rule for an explosion only.
    @Test func aPackageThatIgnoresCombatLetsABlastHurtBystanders() throws {
        let coordinator = coordinator()
        let loop = try #require(coordinator.loop)
        loop.startCombat(Self.mage, with: .player)
        CombatLoopFixture.run(loop, seconds: 0.1)
        world.combatIgnorers = [Self.mage]
        let damage = coordinator.shared.damage
        #expect(coordinator.applyHealthDamage(5, to: Self.farmer, attacker: Self.mage))
        #expect(!damage.applyHealthDamage(5, to: Self.farmer, attacker: Self.mage, kind: .ranged))
    }

    /// On Master an NPC loses half, whoever strikes it, and the player loses double.
    @Test func theVictimDecidesTheDifficultyOfABlow() {
        let coordinator = coordinator()
        coordinator.difficulty = .master
        coordinator.applyHealthDamage(8, to: Self.farmer, attacker: Self.mage)
        coordinator.applyHealthDamage(8, to: Self.farmer, attacker: .player)
        coordinator.applyHealthDamage(8, to: .player, attacker: .player)
        #expect(world.damage.map(\.amount) == [4, 4, 16])
        #expect(coordinator.difficultyFactor(onDamageTo: Self.farmer) == 0.5)
        #expect(coordinator.difficultyFactor(onDamageTo: .player) == 2)
    }
}
