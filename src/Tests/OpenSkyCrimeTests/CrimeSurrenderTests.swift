// When guards seek the arrest, the surrender, crimes a yield deletes, and the "being arrested"
// mark (docs/skyrim/crime/violent-crimes.md).

@testable import OpenSkyCrime
import OpenSkyCrimeFixtures
@testable import OpenSkyCrimeInterface
@testable import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import Testing

@MainActor
struct CrimeSurrenderTests {
    private static let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
    private static let owner = CrimeFixture.key(CrimeFixture.Actors.resident)
    private static let guardKey = CrimeFixture.key(CrimeFixture.Actors.shopkeeper)

    /// The player struck `owner`, and `guardKey` stands near.
    private static func assault() throws
        -> (coordinator: CrimeCoordinator, world: FakeCrimeSessionWorld)
    {
        let world = FakeCrimeSessionWorld()
        world.living = [
            CrimeObserver(key: owner, feet: SIMD3(100, 0, 0)),
            CrimeObserver(key: guardKey, feet: SIMD3(500, 0, 0))
        ]
        let coordinator = try CrimeAlarmTests.coordinator(world, witnesses: [owner])
        coordinator.reportAssault(on: owner, wasHostile: false)
        return (coordinator, world)
    }

    @Test func aReportedAssaultMakesTheVictimAngryAndTheGuardsAttack() throws {
        let (coordinator, _) = try Self.assault()
        #expect(coordinator.guards.seeking == [Self.hold])
        #expect(coordinator.guards.enemySince[Self.hold] != nil)
        #expect(coordinator.isAngry(Self.owner))
        #expect(!coordinator.isAngry(Self.guardKey))
    }

    @Test func seekingEndsAfterFiveMinutesOnceNoGuardFights() throws {
        let (coordinator, world) = try Self.assault()
        world.playerTargets = [Self.guardKey]
        coordinator.advanceReports(by: 299)
        coordinator.stepGuardResponse()
        #expect(coordinator.guards.seeking == [Self.hold])
        coordinator.advanceReports(by: 1)
        coordinator.stepGuardResponse()
        #expect(coordinator.guards.seeking == [Self.hold])
        world.playerTargets = [Self.owner]
        coordinator.stepGuardResponse()
        #expect(coordinator.guards.seeking.isEmpty)
        #expect(coordinator.guards.enemySince[Self.hold] != nil, "an enemy for a whole day")
    }

    @Test func theEnemyStateEndsAfterADay() throws {
        let (coordinator, world) = try Self.assault()
        world.gameSeconds = (world.gameSeconds ?? 0) + GuardResponseState.enemyGameSeconds
        coordinator.stepGuardResponse()
        #expect(coordinator.guards.enemySince.isEmpty)
        #expect(coordinator.guards.seeking.isEmpty)
    }

    @Test func aSurrenderBringsAGuardToArrestUntilThePlayerDraws() throws {
        let (coordinator, _) = try Self.assault()
        #expect(!coordinator.surrender(to: []))
        #expect(!coordinator.surrender(to: [Self.owner]))
        #expect(coordinator.surrender(to: [Self.guardKey]))
        #expect(coordinator.guards.seeking.isEmpty)
        #expect(coordinator.alarm.witnesses[Self.guardKey]?.role == .pursue)
        #expect(coordinator.crimeGold(of: Self.hold) > 0)
        #expect(!coordinator.surrender(to: [Self.guardKey]), "nobody seeks the arrest now")

        coordinator.resumeResistance()
        #expect(coordinator.guards.seeking == [Self.hold])
        #expect(coordinator.guards.surrenderedTo.isEmpty)
    }

    @Test func aGuardTakesUpACrimeThatWasForgotten() throws {
        let (coordinator, _) = try Self.assault()
        coordinator.alarm.witnesses = [:]
        coordinator.alarm.crimes = [:]
        #expect(coordinator.surrender(to: [Self.guardKey]))
        #expect(coordinator.alarm.crimes.values.map(\.kind) == [.assault])
        #expect(coordinator.alarm.answering[.player] == [Self.guardKey])
    }

    @Test func aYieldDeletesTheNewestCrimesButNotTheirGold() throws {
        let (coordinator, _) = try Self.assault()
        let gold = coordinator.crimeGold(of: Self.hold)
        #expect(coordinator.isRecentVictim(Self.owner))
        #expect(!coordinator.isRecentVictim(Self.guardKey))
        _ = coordinator.takeCommands()
        coordinator.forgiveCrimes(against: [Self.owner])
        #expect(coordinator.crimeGold(of: Self.hold) == gold)
        #expect(coordinator.pendingReports.isEmpty)
        #expect(coordinator.alarm.crimes.isEmpty)
        #expect(coordinator.alarm.witnesses.isEmpty)
        #expect(!coordinator.isAngry(Self.owner))
        #expect(coordinator.guards.seeking.isEmpty)
        #expect(coordinator.takeCommands().contains(.setPlayerEnemy(false, of: Self.hold)))
    }

    @Test func aCrimeOlderThanTenSecondsStays() throws {
        let (coordinator, _) = try Self.assault()
        coordinator.advanceReports(by: 10.5)
        #expect(!coordinator.isRecentVictim(Self.owner))
        coordinator.forgiveCrimes(against: [Self.owner])
        #expect(!coordinator.pendingReports.isEmpty)
        #expect(coordinator.isAngry(Self.owner))
        #expect(coordinator.guards.seeking == [Self.hold])
    }

    @Test func theBeingArrestedMarkMakesWitnessesDropTheirCrimes() throws {
        let (coordinator, _) = try Self.assault()
        let gold = coordinator.crimeGold(of: Self.hold)
        _ = coordinator.takeCommands()
        coordinator.markBeingArrested()
        coordinator.stepBeingArrested()
        #expect(coordinator.lastViolentCrime == nil)
        #expect(coordinator.guards.seeking.isEmpty)
        #expect(!coordinator.isAngry(Self.owner))
        #expect(coordinator.alarm.witnesses.isEmpty)
        #expect(coordinator.crimeGold(of: Self.hold) == gold)
        #expect(coordinator.takeCommands().contains(.setPlayerEnemy(false, of: Self.hold)))
    }

    /// The victim speaks for itself, so the limit counts only the others.
    @Test func theVictimAndAtMostTwoWitnessesSpeak() throws {
        let world = FakeCrimeSessionWorld()
        let others = (1 ... 3).map { ReferenceKey.generated(UInt64($0)) }
        let coordinator = try CrimeAlarmTests.coordinator(
            world, witnesses: [Self.owner] + others
        )
        for key in others {
            world.profiles[key] = ActorSocialProfile(key: key, crimeFaction: Self.hold)
        }
        coordinator.reportAssault(on: Self.owner, wasHostile: false)
        let speakers = Self.speakers(of: "ASSA", in: coordinator.takeCommands())
        #expect(speakers.first == Self.owner)
        #expect(speakers.count == 3)
    }

    @Test func anActorWithNoCrimeFactionSaysNothing() throws {
        let world = FakeCrimeSessionWorld()
        let animal = ReferenceKey.generated(1)
        let coordinator = try CrimeAlarmTests.coordinator(world, witnesses: [animal])
        world.profiles[animal] = ActorSocialProfile(key: animal)
        coordinator.reportAssault(on: animal, wasHostile: false)
        #expect(Self.speakers(of: "ASSA", in: coordinator.takeCommands()).isEmpty)
    }

    private static func speakers(
        of subtype: String, in commands: [CrimeCommand]
    ) -> [ReferenceKey] {
        commands.compactMap {
            if case .sayTopic(subtype, let speaker) = $0 {
                speaker
            } else {
                nil
            }
        }
    }
}
