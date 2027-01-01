// The player answers for a murder by a teammate; an assault stays the teammate's own
// (docs/skyrim/crime/bounty.md).

import OpenSkyConditions
@testable import OpenSkyCrime
import OpenSkyCrimeFixtures
@testable import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
import Testing

@MainActor
struct FollowerCrimeTests {
    private static let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
    private static let victim = CrimeFixture.key(CrimeFixture.Actors.resident)
    private static let witness = CrimeFixture.key(CrimeFixture.Actors.shopkeeper)
    private static let follower = CrimeFixture.key(0x7C1)
    private static let shop = CellSceneLocation.interior(FormID(0x900))

    private let world = FakeCrimeSessionWorld()

    private struct Witnesses: CrimeWitnessSource {
        func witnesses(of _: ReferenceKey) -> [ReferenceKey] {
            [FollowerCrimeTests.witness]
        }

        func isOffStealthMeter(_: ReferenceKey) -> Bool {
            false
        }
    }

    private func makeCoordinator() throws -> CrimeCoordinator {
        world.references = FakeCrimeReferences(cell: Self.shop)
        world.cellLinks[Self.shop] = FormID(CrimeFixture.Locations.shop)
        world.memberships[Self.victim] = CrimeFixture.state([(CrimeFixture.Factions.hold, 0)])
        world.profiles[Self.victim] = ActorSocialProfile(
            key: Self.victim,
            memberships: CrimeFixture.state([(CrimeFixture.Factions.hold, 0)]),
            crimeFaction: Self.hold
        )
        return try CrimeCoordinator(
            world: world,
            data: CrimeSessionData(
                runtime: CrimeFixture.runtime(), locations: CrimeFixture.locationStore(),
                pluginName: CrimeFixture.pluginName
            ),
            witnesses: Witnesses(), storyEvents: nil
        )
    }

    @Test func aTeammatesMurderIsChargedToThePlayer() throws {
        let coordinator = try makeCoordinator()
        world.teammates = [Self.follower]
        coordinator.reportAssault(
            on: Self.victim, wasHostile: false, aggressor: Self.follower
        )
        #expect(coordinator.crimeGold(of: Self.hold) == 0, "an assault is the follower's own")
        coordinator.reportMurder(of: Self.victim)
        #expect(coordinator.crimeGold(of: Self.hold) == 0, "nobody named the killer")
        coordinator.reportMurder(of: Self.victim, by: Self.follower)
        #expect(coordinator.crimeGold(of: Self.hold) == 1000)
        #expect(coordinator.killStatus(of: Self.victim, by: Self.follower) == .reportedMurder)
    }

    @Test func anotherNPCsMurderIsNotThePlayers() throws {
        let coordinator = try makeCoordinator()
        coordinator.reportAssault(
            on: Self.victim, wasHostile: false, aggressor: Self.follower
        )
        coordinator.reportMurder(of: Self.victim, by: Self.follower)
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
        #expect(coordinator.killStatus(of: Self.victim, by: Self.follower) == .notMurder)
    }

    /// Self-defence: the victim struck the follower first.
    @Test func aTeammateThatDefendsItselfMurdersNobody() throws {
        let coordinator = try makeCoordinator()
        world.teammates = [Self.follower]
        coordinator.reportMurder(of: Self.victim, by: Self.follower)
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
    }
}
