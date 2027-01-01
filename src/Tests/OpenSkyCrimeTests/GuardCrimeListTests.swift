// The crimes a guard chases for, the count of answers, and the order of the actor list.

@testable import OpenSkyCrime
import OpenSkyCrimeFixtures
@testable import OpenSkyCrimeInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyWorldState
import Testing

@MainActor
struct GuardCrimeListTests {
    private static let guardKey = CrimeFixture.key(CrimeFixture.Actors.shopkeeper)
    private static let hold = CrimeFixture.key(CrimeFixture.Factions.hold)

    private static func raise(_ kind: CrimeKind, _ coordinator: CrimeCoordinator) {
        coordinator.raiseAlarm(
            CrimeEvent(kind: kind, perpetrator: .player, witnessed: true), faction: hold,
            gold: 40, direct: [guardKey]
        )
    }

    @Test func theNewestCrimeIsInFrontUntilTheArrest() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try CrimeAlarmTests.coordinator(world, witnesses: [Self.guardKey])
        let runtime = try #require(coordinator.reporter?.runtime)
        #expect(runtime.newestCrime(of: Self.guardKey) == nil)
        Self.raise(.theft, coordinator)
        Self.raise(.trespass, coordinator)
        #expect(runtime.newestCrime(of: Self.guardKey) == .trespass)
        coordinator.markBeingArrested()
        #expect(runtime.newestCrime(of: Self.guardKey) == nil)
    }

    /// The fifth answer takes the crime but adds nothing, also for a guard that answered.
    @Test func theCountIsOfAnswers() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try CrimeAlarmTests.coordinator(world, witnesses: [Self.guardKey])
        for kind in [CrimeKind.theft, .theft, .theft, .trespass, .theft] {
            Self.raise(kind, coordinator)
        }
        #expect(coordinator.alarm.answers[.player] == 4)
        #expect(coordinator.reporter?.runtime.newestCrime(of: Self.guardKey) == .trespass)
        #expect(coordinator.alarm.crimes.values.allSatisfy { $0.takenBy == Self.guardKey })
        coordinator.stepGuardResponse()
        #expect(coordinator.alarm.answers[.player] == nil, "the player is not in combat")
    }

    @Test func aGuardThatStopsItsFightLowersTheCount() {
        var alarm = CrimeAlarmState()
        alarm.answers[.player] = 4
        alarm.settleAnswers(fighting: [Self.guardKey], isInCombat: true, enemies: 0)
        #expect(alarm.answers[.player] == 4)
        alarm.settleAnswers(fighting: [], isInCombat: true, enemies: 1)
        #expect(alarm.answers[.player] == 3)
    }

    /// A, B, C, and D arrive in turn, and A leaves.
    @Test func theLastActorTakesTheFreePlace() {
        let keys = (1 ... 4).map(ReferenceKey.generated)
        var list = FullAIActorList()
        for count in 1 ... 4 {
            #expect(list.update(to: Set(keys.prefix(count))) == [keys[count - 1]])
        }
        list.update(to: Set(keys.dropFirst()))
        #expect(list.actors == [keys[3], keys[1], keys[2]])
    }
}
