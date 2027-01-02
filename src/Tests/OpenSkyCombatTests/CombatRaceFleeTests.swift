// The race flags 2 `0x2` rule read through the combat coordinator's loop world.
// No game assets.

@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyFormatsESM
import OpenSkyGameData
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

    /// A ridden mount the gate refuses starts no combat; any other actor may.
    @Test func theRiddenMountGateDecidesWhoMayStartCombat() {
        let coordinator = CombatCoordinator(world: FakeCoordinatorWorld(), data: nil)
        let loop = coordinator.loopWorld
        #expect(coordinator.riddenMountGate(Self.deer) == nil)
        #expect(loop.combatMayStart(Self.deer))
        coordinator.riddenMountGate = { _ in
            RiddenMountCombatGate(hasHorseKeyword: true, raceFlags: [], riderIsPlayer: true)
        }
        #expect(!loop.combatMayStart(Self.deer))
        #expect(loop.combatRider(of: Self.deer) == nil)
        coordinator.riddenMountGate = { _ in
            var gate = RiddenMountCombatGate(
                hasHorseKeyword: true, raceFlags: [], riderIsPlayer: false
            )
            gate.npcRider = .generated(77)
            return gate
        }
        #expect(loop.combatRider(of: Self.deer) == .generated(77))
        #expect(FakeCombatWorld().combatMayStart(Self.deer))
    }
}

extension FakeCoordinatorWorld {
    func raceBehaviourFlags(of key: ReferenceKey) -> RaceProperties.Flags2 {
        raceFlags[key] ?? []
    }
}
