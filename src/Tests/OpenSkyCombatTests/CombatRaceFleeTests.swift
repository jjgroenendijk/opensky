// The race flags 2 `0x2` rule read through the combat coordinator's loop world.
// No game assets.

@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyFormatsESM
import Testing

@MainActor
struct CombatRaceFleeTests {
    private static let deer = ReferenceKey.generated(7)

    /// The rule needs the race flag and both Aggression 0 and Confidence 0.
    @Test func aFleeRaceWithNoAggressionOrConfidenceTurnsOnThePlayer() {
        let world = FakeCoordinatorWorld()
        let coordinator = CombatCoordinator(world: world, data: nil)
        let loop = coordinator.loopWorld
        world.values[Self.deer] = [0: 0, 1: 0]
        #expect(!loop.combatFleesInsteadOfFighting(Self.deer), "no race flag")
        world.raceFlags[Self.deer] = [.fleesInsteadOfFighting]
        #expect(loop.combatFleesInsteadOfFighting(Self.deer))
        world.values[Self.deer] = [0: 0, 1: 2]
        #expect(!loop.combatFleesInsteadOfFighting(Self.deer))
        world.values[Self.deer] = [0: 0]
        #expect(!loop.combatFleesInsteadOfFighting(Self.deer), "a missing value is not 0")
        #expect(FakeCombatWorld().combatFleesInsteadOfFighting(Self.deer) == false)
    }
}

extension FakeCoordinatorWorld {
    func raceBehaviourFlags(of key: ReferenceKey) -> RaceProperties.Flags2 {
        raceFlags[key] ?? []
    }
}
