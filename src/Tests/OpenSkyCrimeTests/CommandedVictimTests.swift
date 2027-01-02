// Crimes against a commanded actor, such as a raised corpse, and the gold a witness adds later
// (docs/skyrim/crime/violent-crimes.md#the-later-charge-of-a-witness).

import OpenSkyConditions
@testable import OpenSkyCrime
import OpenSkyCrimeFixtures
@testable import OpenSkyCrimeInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import Testing

@MainActor
struct CommandedVictimTests {
    private static let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
    private static let victim = CrimeFixture.key(CrimeFixture.Actors.resident)
    private static let witness = CrimeFixture.key(CrimeFixture.Actors.shopkeeper)

    private let coordinator: CrimeCoordinator
    private let world: FakeCrimeSessionWorld

    init() throws {
        coordinator = try BountyStatisticsTests.coordinator(witnesses: [Self.witness])
        world = try #require(coordinator.world as? FakeCrimeSessionWorld)
        world.commanders[Self.victim] = .generated(77)
    }

    @Test func aBlowOnARaisedActorAddsNoGoldAndItsDeathIsNoMurder() {
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
        #expect(!coordinator.cares(Self.witness, aboutCrimeAgainst: Self.victim))
        #expect(coordinator.killStatus(of: Self.victim, by: .player) == .notMurder)
        coordinator.reportMurder(of: Self.victim, by: .player)
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
        #expect(coordinator.murders.isEmpty)
    }

    @Test func aWitnessAddsTheAssaultGoldOnceWithoutAnArrest() {
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        _ = coordinator.takeCommands()
        coordinator.isBeingArrested = true
        coordinator.chargeLaterAssault(on: Self.victim, by: Self.witness)
        let gold = coordinator.crimeGold(of: Self.hold)
        #expect(gold > 0)
        #expect(!coordinator.isBeingArrested)
        #expect(coordinator.pendingReports.isEmpty)
        #expect(coordinator.takeCommands().contains(.setPlayerEnemy(true, of: Self.hold)))
        coordinator.chargeLaterAssault(on: Self.victim, by: Self.witness)
        #expect(coordinator.crimeGold(of: Self.hold) == gold)
    }

    @Test func aWitnessWithoutACrimeFactionAddsNothing() {
        world.profiles[Self.witness] = nil
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        _ = coordinator.takeCommands()
        coordinator.chargeLaterAssault(on: Self.victim, by: .generated(78))
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
        #expect(coordinator.takeCommands().isEmpty)
    }
}
