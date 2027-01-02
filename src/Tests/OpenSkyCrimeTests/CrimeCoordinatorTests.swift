// The crime shell over a fake world: the assault, murder, and trespass hooks,
// one guard tick, and the readout's bounty and membership controls. The
// sentences and lists are tested in `CrimeCoreTests`.

import OpenSkyConditions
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
struct CrimeCoordinatorTests {
    private static let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
    private static let guards = CrimeFixture.key(CrimeFixture.Factions.guards)
    private static let shop = CellSceneLocation.interior(FormID(0x900))
    private static let victim = CrimeFixture.key(CrimeFixture.Actors.resident)
    private static let guardKey = CrimeFixture.key(CrimeFixture.Actors.shopkeeper)

    /// A coordinator whose every cell sits in the hold, watched by one witness.
    private static func coordinator(
        _ world: FakeCrimeSessionWorld,
        storyEvents: StoryEventRecorder? = nil,
        texts: CrimeTexts = .vanilla
    ) throws -> CrimeCoordinator {
        let coordinator = try CrimeCoordinator(
            world: world,
            data: CrimeSessionData(
                runtime: CrimeFixture.runtime(),
                locations: CrimeFixture.locationStore(),
                pluginName: CrimeFixture.pluginName,
                texts: texts
            ),
            witnesses: FixedCrimeWitnesses(watching: .player, by: [Self.victim]),
            storyEvents: storyEvents
        )
        world.currentCellLocation = Self.shop
        world.references = FakeCrimeReferences(cell: Self.shop)
        world.cellLinks[Self.shop] = FormID(CrimeFixture.Locations.shop)
        world.profiles[Self.victim] = ActorSocialProfile(
            key: Self.victim, crimeFaction: CrimeFixture.key(CrimeFixture.Factions.hold)
        )
        return coordinator
    }

    private static func hostility(_ commands: [CrimeCommand]) -> GuardCrimeHostility? {
        commands.compactMap {
            if case let .applyGuardHostility(hostility) = $0 {
                hostility
            } else {
                nil
            }
        }.last
    }

    @Test func onlyTheFirstBlowOfAFightIsAnAssault() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        let first = coordinator.crimeGold(of: Self.hold)
        coordinator.reportAssault(on: Self.victim, wasHostile: false)

        #expect(first > 0)
        #expect(coordinator.crimeGold(of: Self.hold) == first)
        #expect(coordinator.lastCrime.text.hasPrefix("Assault: \(first) bounty with"))
    }

    @Test func aVampireFeedAngersTheVictimUnlessItIsWilling() throws {
        let world = FakeCrimeSessionWorld()
        world.hasFactionData = true
        let willing = CrimeFixture.key(CrimeFixture.Factions.willing)
        world.memberships[Self.victim] = ActorFactionState(memberships: [
            ActorFactionMembership(faction: willing, rank: 0)
        ])
        let coordinator = try Self.coordinator(world)
        coordinator.reportVampireFeed(on: Self.victim)
        #expect(coordinator.alarm.angry.isEmpty)
        world.memberships[Self.victim] = nil
        coordinator.reportVampireFeed(on: Self.victim)
        #expect(coordinator.alarm.angry == [Self.victim])
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
    }

    @Test func aBountyShowsItsNotice() throws {
        let world = FakeCrimeSessionWorld()
        var texts = CrimeTexts.vanilla
        texts.bountyAdded = "bounty for"
        let coordinator = try Self.coordinator(world, texts: texts)
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        let gold = coordinator.crimeGold(of: Self.hold)

        // The faction of the fixture has an editor ID and no name.
        #expect(coordinator.takeCommands().contains(.showNotice("\(gold) bounty for ")))
    }

    @Test func selfDefenseAndAnotherAggressorAreNoCrime() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        coordinator.reportAssault(on: Self.victim, wasHostile: true)
        coordinator.reportAssault(on: Self.victim, wasHostile: false, aggressor: Self.guardKey)
        coordinator.reportMurder(of: Self.victim)

        #expect(coordinator.crimeGold(of: Self.hold) == 0)
    }

    @Test func aDeathIsMurderOnlyAfterThePlayerStruckFirst() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        let assault = coordinator.crimeGold(of: Self.hold)
        coordinator.reportMurder(of: Self.victim)

        #expect(coordinator.crimeGold(of: Self.hold) > assault)
        #expect(coordinator.lastCrime.text.hasPrefix("Murder:"))
    }

    @Test func aReportedMurderFiresTheCrimeEventsAndSetsTheKillStatus() throws {
        let world = FakeCrimeSessionWorld()
        let recorder = StoryEventRecorder()
        let coordinator = try Self.coordinator(world, storyEvents: recorder)
        #expect(coordinator.killStatus(of: Self.victim, by: .player) == .notMurder)
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        coordinator.reportMurder(of: Self.victim)
        coordinator.reportMurder(of: Self.victim)
        #expect(recorder.events("ADCR").isEmpty)
        coordinator.advanceReports(by: 31)

        #expect(recorder.events("ASSU").map(\.actor1) == [Self.victim])
        let gold = recorder.events("ADCR")
        #expect(gold.map(\.value2) == [Float(StoryCrimeType.murder.rawValue)])
        #expect(gold.allSatisfy { $0.actor2 == .player && $0.value1 > 0 && $0.form != nil })
        #expect(coordinator.killStatus(of: Self.victim, by: .player) == .reportedMurder)
        #expect(coordinator.killStatus(of: Self.victim, by: Self.guardKey) == .notMurder)
    }

    @Test func aDetectingGuardWithNoDialogueIsHeldOffAndResumed() throws {
        let world = FakeCrimeSessionWorld()
        let recorder = StoryEventRecorder()
        let coordinator = try Self.coordinator(world, storyEvents: recorder)
        coordinator.reporter?.runtime.setCrimeGold(100, of: Self.hold)
        world.gameSeconds = 0
        world.playerFeet = .zero
        world.observers = [CrimeObserver(key: Self.guardKey, feet: [10, 0, 0])]
        world.profiles[Self.guardKey] = ActorSocialProfile(
            key: Self.guardKey,
            memberships: CrimeFixture.state([(CrimeFixture.Factions.guards, 0)]),
            crimeFaction: Self.hold
        )
        let commands = coordinator.advanceGuardResponse()

        #expect(world.spokenTo == [Self.guardKey])
        #expect(world.resumed == [Self.guardKey])
        #expect(coordinator.lastGuard.text.hasPrefix("Guard could not open"))
        // An old bounty with no crime this guard took counts as theft.
        #expect(recorder.events("ARRT").first?.value1 == Float(StoryCrimeType.steal.rawValue))
        #expect(Self.hostility(commands)?.bounties.mapValues(\.gold) == [Self.hold: 100])
    }

    /// UESP "Skyrim:Pickpocket": a guard sent away quietly ends the catch's refusal.
    /// A conversation left with the bounty owed is resisting arrest instead.
    @Test(arguments: [true, false])
    func aGuardSentAwayQuietlySettlesThePickpocketCatches(bribed: Bool) throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        coordinator.reporter?.runtime.setCrimeGold(100, of: Self.hold)
        world.gameSeconds = 0
        world.playerFeet = .zero
        world.dialogueOpens = true
        world.observers = [CrimeObserver(key: Self.guardKey, feet: [10, 0, 0])]
        world.profiles[Self.guardKey] = ActorSocialProfile(
            key: Self.guardKey,
            memberships: CrimeFixture.state([(CrimeFixture.Factions.guards, 0)]),
            crimeFaction: Self.hold
        )
        _ = coordinator.advanceGuardResponse()
        #expect(world.spokenTo == [Self.guardKey])

        if bribed {
            coordinator.reporter?.runtime.setCrimeGold(0, of: Self.hold)
        }
        world.isDialogueOpen = false
        let settled = coordinator.advanceGuardResponse()
            .contains(.settlePickpocketCatches(Self.hold, forgotten: true))
        #expect(settled == bribed)
    }

    @Test func aFarGuardPursuesAndRepathsOnlyWhenThePlayerMoves() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        coordinator.reporter?.runtime.setCrimeGold(100, of: Self.hold)
        world.gameSeconds = 0
        world.playerFeet = .zero
        world.observers = [CrimeObserver(key: Self.guardKey, feet: [5000, 0, 0])]
        world.profiles[Self.guardKey] = ActorSocialProfile(
            key: Self.guardKey,
            memberships: CrimeFixture.state([(CrimeFixture.Factions.guards, 0)]),
            crimeFaction: Self.hold
        )
        #expect(!coordinator.isPlayerPursued)
        _ = coordinator.advanceGuardResponse()

        #expect(coordinator.isPlayerPursued)
        #expect(coordinator.isPursuing(Self.guardKey))
        #expect(!coordinator.isPursuing(.player))
        #expect(coordinator.chasedCriminal(by: Self.guardKey) == .player)
        #expect(coordinator.chasedCriminal(by: .player) == nil)
        #expect(world.moved[Self.guardKey] == .zero)
        #expect(world.suspended.contains(Self.guardKey))
        #expect(coordinator.lastGuard.text.contains("pursuing"))
    }

    @Test func thePanelMovesAndClearsTheSelectedBounty() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        coordinator.factionPanel.bountyFaction = Self.hold
        coordinator.factionPanel.modifySelectedBounty(by: 1500, violent: true)
        #expect(coordinator.crimeGold(of: Self.hold) == 1500)
        #expect(Self.hostility(coordinator.takeCommands())?.bounties
            .mapValues(\.gold) == [Self.hold: 1500])

        let text = coordinator.factionPanel.clearSelectedBounty().text
        #expect(text == "Cleared 1500 gold owed to CrimeFactionHold.")
        #expect(coordinator.factionPanel.snapshot.lastActionText == text)
    }

    @Test func resistingTurnsTheHoldsGuardsAgainstThePlayer() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        let text = coordinator.factionPanel.resistArrestWithSelectedFaction().text
        #expect(text == "Resisted arrest with CrimeFactionHold.")
        #expect(coordinator.guards.seeking == [Self.hold])
        let commands = coordinator.takeCommands()
        #expect(Self.hostility(commands)?.seeksArrest == [Self.hold])
        #expect(commands.contains(.setPlayerEnemy(true, of: Self.hold)))
    }

    @Test func anAssaultAndAMurderMakeThePlayerAnEnemy() throws {
        let coordinator = try Self.coordinator(FakeCrimeSessionWorld())
        let enemy = CrimeCommand.setPlayerEnemy(true, of: Self.hold)
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        #expect(coordinator.takeCommands().contains(enemy))
        coordinator.reportMurder(of: Self.victim)
        #expect(coordinator.takeCommands().contains(enemy))
    }

    @Test func joinAndLeaveActOnThePlayerByDefault() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        coordinator.factionPanel.membershipFaction = Self.guards
        #expect(coordinator.factionPanel.joinSelectedFaction(rank: 1).text
            == "The player is in GuardFaction at rank 1.")
        #expect(world.memberships[.player]?.isMember(of: Self.guards) == true)
        #expect(coordinator.factionPanel.leaveSelectedFaction()
            .text == "The player left GuardFaction.")
    }

    @Test func withoutFactionDataThePanelIsUnavailable() throws {
        let world = FakeCrimeSessionWorld()
        world.hasFactionData = false
        let coordinator = try Self.coordinator(world)
        #expect(!coordinator.factionPanel.snapshot.isAvailable)
        #expect(coordinator.factionPanel.joinSelectedFaction(rank: 0).text
            == CrimeFactionControlSnapshot.unavailable.lastActionText)
    }

    @Test func theCachedConditionSeamFollowsEveryCrimeChange() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        func expectFresh() {
            let cached = coordinator.conditionResolution()
            let fresh = CrimeConditionResolution(crime: coordinator)
            #expect(cached.situation == fresh.situation)
            #expect(cached.currentCrimeFaction == fresh.currentCrimeFaction)
        }
        expectFresh()
        #expect(coordinator.conditionResolution().currentCrimeFaction == Self.hold)

        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        expectFresh()
        #expect(coordinator.conditionResolution().situation?.victims == [Self.victim])

        coordinator.reportMurder(of: Self.victim)
        expectFresh()
        world.currentCellLocation = nil
        expectFresh()
        #expect(coordinator.conditionResolution().currentCrimeFaction == nil)
    }
}

extension CrimeCoordinatorTests {
    @Test func anAttackIsReportedOnce() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        #expect(coordinator.reportsPlayerCrimes)
        #expect(!coordinator.hasReportedAttack(on: Self.victim, by: .player))
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        #expect(coordinator.hasReportedAttack(on: Self.victim, by: .player))
        #expect(!coordinator.hasReportedAttack(on: Self.victim, by: Self.guardKey))
        coordinator.actorFirstStrikes = [
            ActorStrike(aggressor: Self.guardKey, target: Self.victim)
        ]
        #expect(coordinator.hasReportedAttack(on: Self.victim, by: Self.guardKey))
    }
}
