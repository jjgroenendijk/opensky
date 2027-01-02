// The alarm over a fake world: a guard pursues, a victim fights, an owner takes its
// item back, and a caught pickpocket's target speaks.
// See docs/skyrim/crime/reports.md#the-alarm.

@testable import OpenSkyCrime
import OpenSkyCrimeFixtures
@testable import OpenSkyCrimeInterface
@testable import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyWorldState
import Testing

@MainActor
struct CrimeAlarmTests {
    private static let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
    private static let shop = CellSceneLocation.interior(FormID(0x900))
    private static let owner = CrimeFixture.key(CrimeFixture.Actors.resident)
    private static let guardKey = CrimeFixture.key(CrimeFixture.Actors.shopkeeper)
    private static let ring = FormID(0x7A0)
    /// The owner of every stolen thing: a faction `owner` is a member of.
    static let shopkeepers = ReferenceOwner.faction(
        CrimeFixture.key(CrimeFixture.Factions.shopkeepers), requiredRank: 0
    )

    static func coordinator(
        _ world: FakeCrimeSessionWorld, witnesses: [ReferenceKey]
    ) throws -> CrimeCoordinator {
        var watchers = FixedCrimeWitnesses(watching: .player, by: witnesses)
        watchers.detection = 10
        let coordinator = try CrimeCoordinator(
            world: world,
            data: CrimeSessionData(
                runtime: CrimeFixture.runtime(),
                locations: CrimeFixture.locationStore(),
                pluginName: CrimeFixture.pluginName
            ),
            witnesses: watchers,
            storyEvents: nil
        )
        world.currentCellLocation = Self.shop
        world.references = FakeCrimeReferences(cell: Self.shop)
        world.cellLinks[Self.shop] = FormID(CrimeFixture.Locations.shop)
        world.playerFeet = .zero
        world.gameSeconds = 86400 * 2
        world.itemValues[Self.ring] = 100
        world.memberships[Self.owner] = CrimeFixture
            .state([(CrimeFixture.Factions.shopkeepers, 0)])
        world.profiles[Self.owner] = ActorSocialProfile(
            key: Self.owner,
            memberships: CrimeFixture.state([(CrimeFixture.Factions.shopkeepers, 0)]),
            crimeFaction: Self.hold
        )
        world.profiles[Self.guardKey] = ActorSocialProfile(
            key: Self.guardKey,
            memberships: CrimeFixture.state([(CrimeFixture.Factions.guards, 0)]),
            crimeFaction: Self.hold
        )
        return coordinator
    }

    private static func steal(_ coordinator: CrimeCoordinator) {
        coordinator.reporter?.reportTheft(
            of: (ring, 1), from: CrimeFixture.key(0x7B0), owner: shopkeepers,
            by: .player
        )
    }

    @Test func aGuardPursuesAndTheAssaultVictimFightsBack() throws {
        let world = FakeCrimeSessionWorld()
        world.living = [
            CrimeObserver(key: Self.owner, feet: SIMD3(100, 0, 0)),
            CrimeObserver(key: Self.guardKey, feet: SIMD3(500, 0, 0))
        ]
        let coordinator = try Self.coordinator(world, witnesses: [Self.owner])
        coordinator.reportAssault(on: Self.owner, wasHostile: false)

        #expect(coordinator.alarm.witnesses[Self.guardKey]?.role == .pursue)
        #expect(coordinator.alarm.witnesses[Self.owner]?.role == .fight)
        #expect(coordinator.alarm.fighters[Self.owner] == [.player])
        #expect(coordinator.alarm.crimes.values.first?.takenBy == Self.guardKey)

        _ = coordinator.takeCommands()
        coordinator.advanceReports(by: 3)
        #expect(coordinator.takeCommands().contains(.sayTopic("PURS", by: Self.guardKey)))
    }

    /// The crime that nobody else knows is gone with the memory of its last witness.
    @Test func aWitnessThatForgetsItsCrimesEndsTheAlarm() throws {
        let world = FakeCrimeSessionWorld()
        world.living = [CrimeObserver(key: Self.owner, feet: SIMD3(1000, 0, 0))]
        let coordinator = try Self.coordinator(world, witnesses: [Self.owner])
        Self.steal(coordinator)
        #expect(coordinator.alarm.crimes.count == 1)
        coordinator.forgetSeenCrimes(by: Self.guardKey)
        #expect(coordinator.alarm.crimes.count == 1, "it saw nothing")
        coordinator.forgetSeenCrimes(by: Self.owner)
        #expect(coordinator.alarm.crimes.isEmpty)
        #expect(coordinator.alarm.witnesses.isEmpty)
    }

    @Test func aGuardOfAnotherFactionTakesTheCrimeAndItsGold() throws {
        let world = FakeCrimeSessionWorld()
        let tolerant = CrimeFixture.key(CrimeFixture.Factions.tolerant)
        world.living = [CrimeObserver(key: Self.guardKey, feet: SIMD3(500, 0, 0))]
        let coordinator = try Self.coordinator(world, witnesses: [Self.owner, Self.guardKey])
        world.profiles[Self.guardKey] = ActorSocialProfile(
            key: Self.guardKey,
            memberships: CrimeFixture.state([(CrimeFixture.Factions.guards, 0)]),
            crimeFaction: tolerant
        )
        coordinator.reportAssault(on: Self.owner, wasHostile: false)

        #expect(coordinator.crimeGold(of: Self.hold) == 0)
        #expect(coordinator.crimeGold(of: tolerant) > 0)
        #expect(coordinator.pendingReports.map(\.faction) == [tolerant])
    }

    /// One chest is one theft: the price is that of the total, and all of it goes back.
    @Test func aContainerTheftIsOneCrimeForItsTotal() throws {
        let world = FakeCrimeSessionWorld()
        world.living = [CrimeObserver(key: Self.owner, feet: SIMD3(1000, 0, 0))]
        let coordinator = try Self.coordinator(world, witnesses: [Self.owner])
        let cup = FormID(0x7A1)
        world.itemValues[cup] = 30
        let outcome = try #require(coordinator.reporter).reportContainerTheft(
            of: [StolenStack(item: Self.ring, count: 1), StolenStack(item: cup, count: 2)],
            from: CrimeFixture.key(0x7B0), owner: Self.shopkeepers, by: .player
        )

        #expect(coordinator.alarm.crimes.count == 1)
        #expect(outcome.gold == 80, "half of the total value")
        #expect(coordinator.crimeGold(of: Self.hold) == outcome.gold)
        #expect(coordinator.takeCommands().contains(.incrementStat("Items Stolen", by: 3)))

        coordinator.advanceReports(by: 1)
        world.living = [CrimeObserver(key: Self.owner, feet: SIMD3(50, 0, 0))]
        coordinator.advanceReports(by: 1)
        #expect(world.givenBack == [Self.owner: [Self.ring, cup, cup]])
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
    }

    /// A copy that belongs to somebody else adds nothing, but each take adds at least 1.
    @Test func aContainerTheftValuesOnlyTheOwnersCopies() throws {
        let world = FakeCrimeSessionWorld()
        world.living = [CrimeObserver(key: Self.owner, feet: SIMD3(1000, 0, 0))]
        let coordinator = try Self.coordinator(world, witnesses: [Self.owner])
        let cup = FormID(0x7A1)
        let rag = FormID(0x7A2)
        world.itemValues[cup] = 30
        world.itemValues[rag] = 0
        let outcome = try #require(coordinator.reporter).reportContainerTheft(
            of: [
                StolenStack(item: cup, count: 3, valuedCount: 1),
                StolenStack(item: cup, count: 1, valuedCount: 0),
                StolenStack(item: rag, count: 5)
            ],
            from: CrimeFixture.key(0x7B0), owner: Self.shopkeepers, by: .player
        )
        #expect(outcome.gold == 16, "half of 30, 1, and 1")
        #expect(coordinator.takeCommands().contains(.incrementStat("Items Stolen", by: 9)))
    }

    @Test func theOwnerWalksUpAndTakesItsItemBack() throws {
        let world = FakeCrimeSessionWorld()
        world.living = [CrimeObserver(key: Self.owner, feet: SIMD3(1000, 0, 0))]
        let coordinator = try Self.coordinator(world, witnesses: [Self.owner])
        Self.steal(coordinator)

        #expect(coordinator.alarm.witnesses[Self.owner]?.role == .takeBack)
        #expect(coordinator.takeCommands().contains(.sayTopic("STEA", by: Self.owner)))
        #expect(coordinator.crimeGold(of: Self.hold) > 0)
        #expect(coordinator.alarm.theftMark.isSet)

        coordinator.advanceReports(by: 1)
        world.living = [CrimeObserver(key: Self.owner, feet: SIMD3(50, 0, 0))]
        coordinator.advanceReports(by: 1)

        #expect(world.givenBack == [Self.owner: [Self.ring]])
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
        #expect(coordinator.pendingReports.isEmpty)
        #expect(coordinator.alarm.witnesses.isEmpty)
        #expect(coordinator.lastAlarm == .tookBack(name: "Actor \(Self.owner)", items: 1))
        #expect(coordinator.alarmReadout.last == "Actor \(Self.owner) took back 1 item(s)")
    }

    @Test func aSecondTheftWithTheMarkSetMakesTheOwnerAngry() throws {
        let world = FakeCrimeSessionWorld()
        world.living = [CrimeObserver(key: Self.owner, feet: SIMD3(1000, 0, 0))]
        let coordinator = try Self.coordinator(world, witnesses: [Self.owner])
        Self.steal(coordinator)
        Self.steal(coordinator)

        #expect(coordinator.alarm.witnesses[Self.owner]?.role == .fight)
        #expect(coordinator.alarm.angry == [Self.owner])
    }

    @Test func anAggressiveOwnerThatHatesThePlayerFightsAtOnce() throws {
        let world = FakeCrimeSessionWorld()
        world.living = [CrimeObserver(key: Self.owner, feet: SIMD3(1000, 0, 0))]
        let coordinator = try Self.coordinator(world, witnesses: [Self.owner])
        world.profiles[Self.owner] = ActorSocialProfile(
            key: Self.owner, aiData: HostilityFixture.aiData(aggression: .aggressive),
            crimeFaction: Self.hold
        )
        world.reactions[Self.owner] = AlarmReactionTerms(relationship: .enemy, faction: nil)
        Self.steal(coordinator)

        let readout = coordinator.alarmReadout
        #expect(readout.witnesses.map(\.role) == ["fight"])
        #expect(readout.fighters.map(\.criminals) == [[.player]])
        #expect(readout.last == "Actor \(Self.owner): fight")
        #expect(readout.theftMarkDay == 2)
    }

    @Test func anOwnerThatCannotReachThePlayerGivesUpAndLetsItGo() throws {
        let world = FakeCrimeSessionWorld()
        world.living = [CrimeObserver(key: Self.owner, feet: SIMD3(1000, 0, 0))]
        let coordinator = try Self.coordinator(world, witnesses: [Self.owner])
        Self.steal(coordinator)
        coordinator.advanceReports(by: 21)
        coordinator.advanceReports(by: 1)

        #expect(coordinator.alarm.witnesses.isEmpty)
        #expect(world.givenBack.isEmpty)
        #expect(coordinator.crimeGold(of: Self.hold) > 0)
    }

    @Test func aCaughtPickpocketsTargetSpeaksAndMarksThePlayer() throws {
        let world = FakeCrimeSessionWorld()
        world.living = [CrimeObserver(key: Self.owner, feet: SIMD3(50, 0, 0))]
        let coordinator = try Self.coordinator(world, witnesses: [Self.owner])
        coordinator.reporter?.reportPickpocket(of: Self.owner)

        #expect(coordinator.takeCommands().contains(.sayTopic("PICC", by: Self.owner)))
        #expect(coordinator.alarm.theftMark.isSet)
        #expect(coordinator.alarm.fighters[Self.owner] == [.player])
    }

    @Test func aWitnessInCombatOrFollowingThePlayerHearsNothing() throws {
        let world = FakeCrimeSessionWorld()
        world.living = [
            CrimeObserver(key: Self.owner, feet: SIMD3(100, 0, 0)),
            CrimeObserver(key: Self.guardKey, feet: SIMD3(500, 0, 0))
        ]
        world.fighting = [Self.guardKey]
        let coordinator = try Self.coordinator(world, witnesses: [Self.owner])
        Self.steal(coordinator)
        #expect(coordinator.alarm.witnesses[Self.guardKey] == nil)
    }

    @Test func aGuardSendsAnNPCThiefAwayAndFightsIt() throws {
        let world = FakeCrimeSessionWorld()
        let thief = CrimeFixture.key(0x7C0)
        world.living = [
            CrimeObserver(key: thief, feet: SIMD3(100, 0, 0)),
            CrimeObserver(key: Self.guardKey, feet: SIMD3(0, 0, 0))
        ]
        let coordinator = try Self.coordinator(world, witnesses: [Self.owner])
        coordinator.reportAssault(on: Self.owner, wasHostile: false, aggressor: thief)

        #expect(coordinator.alarm.fighters[Self.guardKey] == [thief])
        #expect(world.flights.map(\.criminal) == [thief])
        #expect(world.flights.map(\.threat) == [Self.guardKey])

        world.dead = [thief]
        coordinator.advanceReports(by: 1)
        #expect(coordinator.alarm.witnesses[Self.guardKey] == nil)
        #expect(coordinator.alarm.fighters.isEmpty)
    }
}

extension CrimeAlarmTests {
    /// A guard that hears of a marked thief fights at once, and no arrest turns it back.
    @Test func aGuardAttacksAMarkedThief() throws {
        for isMarked in [true, false] {
            let world = FakeCrimeSessionWorld()
            world.living = [
                CrimeObserver(key: Self.owner, feet: SIMD3(100, 0, 0)),
                CrimeObserver(key: Self.guardKey, feet: SIMD3(500, 0, 0))
            ]
            world.attackedOnSight = isMarked ? [.player] : []
            let coordinator = try Self.coordinator(world, witnesses: [Self.owner])
            Self.steal(coordinator)
            #expect(coordinator.alarm.witnesses[Self.guardKey]?.role == .pursue)
            #expect((coordinator.alarm.fighters[Self.guardKey] == [.player]) == isMarked)
        }
    }

    /// Four answers are enough for one criminal, and the fifth guard still counts as a threat it
    /// flees from.
    @Test func aGuardPastTheCapIsStillAThreat() throws {
        let world = FakeCrimeSessionWorld()
        let thief = CrimeFixture.key(0x7C0)
        world.living = [CrimeObserver(key: thief, feet: .zero)]
        let coordinator = try Self.coordinator(world, witnesses: [])
        coordinator.reporter?.witnesses = FixedCrimeWitnesses(
            watching: thief, by: [Self.guardKey]
        )
        coordinator.alarm.answers[thief] = 4
        coordinator.raiseAlarm(
            CrimeEvent(kind: .assault, perpetrator: thief, witnessed: true),
            faction: Self.hold, gold: 0, direct: [Self.guardKey]
        )
        #expect(world.flights.map(\.threat) == [Self.guardKey])
        #expect(coordinator.alarm.fighters.isEmpty)
    }
}
