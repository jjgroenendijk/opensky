// Trespass warnings, the reporting chain from witness to guard, and the jail stay,
// over a fake world.

import OpenSkyConditions
@testable import OpenSkyCrime
import OpenSkyCrimeFixtures
@testable import OpenSkyCrimeInterface
@testable import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyInventoryInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct CrimeReportingTests {
    private typealias Items = InventoryBaselineFixture

    private static let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
    private static let shop = CellSceneLocation.interior(FormID(0x900))
    private static let jail = CellSceneLocation.interior(FormID(0x950))
    private static let victim = CrimeFixture.key(CrimeFixture.Actors.resident)
    private static let guardKey = CrimeFixture.key(CrimeFixture.Actors.shopkeeper)
    private static let belongings = CrimeFixture.key(CrimeFixture.Links.belongingsChest)
    private static let marker = CrimeFixture.key(CrimeFixture.Links.jailMarker)

    private static func coordinator(
        _ world: FakeCrimeSessionWorld,
        witnesses: [ReferenceKey] = [victim],
        storyEvents: StoryEventRecorder? = nil
    ) throws -> CrimeCoordinator {
        let coordinator = try CrimeCoordinator(
            world: world,
            data: CrimeSessionData(
                runtime: CrimeFixture.runtime(),
                locations: CrimeFixture.locationStore(),
                pluginName: CrimeFixture.pluginName
            ),
            witnesses: FixedCrimeWitnesses(watching: .player, by: witnesses),
            storyEvents: storyEvents
        )
        world.currentCellLocation = Self.shop
        world.references = FakeCrimeReferences(cell: Self.shop)
        world.cellLinks[Self.shop] = FormID(CrimeFixture.Locations.shop)
        world.profiles[Self.victim] = ActorSocialProfile(
            key: Self.victim, crimeFaction: CrimeFixture.key(CrimeFixture.Factions.hold)
        )
        world.profiles[Self.guardKey] = ActorSocialProfile(
            key: Self.guardKey,
            memberships: CrimeFixture.state([(CrimeFixture.Factions.guards, 0)]),
            crimeFaction: Self.hold
        )
        return coordinator
    }

    // MARK: - Trespass

    @Test func trespassWarnsTwiceThenChargesAfterTheGracePeriod() throws {
        let world = FakeCrimeSessionWorld()
        world.cellOwners[Self.shop] = RecordOwnership(owner: FormID(CrimeFixture.Factions.hold))
        let coordinator = try Self.coordinator(world)
        coordinator.advanceTrespass(by: 0)
        #expect(coordinator.lastCrime == .trespassWarning(secondsLeft: 30))
        coordinator.advanceTrespass(by: 15)
        #expect(coordinator.lastCrime == .trespassWarning(secondsLeft: 15))
        #expect(coordinator.crimeGold(of: Self.hold) == 0)

        coordinator.advanceTrespass(by: 15)
        let charged = coordinator.crimeGold(of: Self.hold)
        coordinator.advanceTrespass(by: 60)

        #expect(coordinator.lastCrime.text.hasPrefix("Trespass:"))
        #expect(charged > 0)
        #expect(coordinator.crimeGold(of: Self.hold) == charged)
        #expect(coordinator.takeCommands().contains(.incrementStat("Trespasses", by: 1)))
    }

    @Test func enteringAnOwnedCellAndBeingSeenThereRaiseTrespassEvents() throws {
        let world = FakeCrimeSessionWorld()
        world.cellOwners[Self.shop] = RecordOwnership(owner: FormID(CrimeFixture.Factions.hold))
        let recorder = StoryEventRecorder()
        let coordinator = try Self.coordinator(world, storyEvents: recorder)
        coordinator.advanceTrespass(by: 0)
        #expect(recorder.events("TRES").map(\.actor1) == [nil])
        coordinator.advanceTrespass(by: 30)
        coordinator.advanceTrespass(by: 60)
        #expect(recorder.events("TRES").last?.actor1 == Self.victim)
    }

    @Test func anOffLimitsCellChargesWithNoWarningAndAPublicOneNever() throws {
        let world = FakeCrimeSessionWorld()
        world.cellOwners[Self.shop] = RecordOwnership(owner: FormID(CrimeFixture.Factions.hold))
        world.trespassFlags[Self.shop] = CellTrespassFlags(isOffLimits: true)
        let coordinator = try Self.coordinator(world)
        coordinator.advanceTrespass(by: 0)
        #expect(coordinator.lastCrime.text.hasPrefix("Trespass:"))

        let open = FakeCrimeSessionWorld()
        open.cellOwners[Self.shop] = RecordOwnership(owner: FormID(CrimeFixture.Factions.hold))
        open.trespassFlags[Self.shop] = CellTrespassFlags(isPublicArea: true)
        let inn = try Self.coordinator(open)
        inn.advanceTrespass(by: 60)
        #expect(inn.lastCrime == .idle)
        #expect(!inn.isPlayerTrespassing)
    }

    // MARK: - Reporting chain

    @Test func aCrimeWhoseOnlyWitnessDiesInsideTheWindowCostsNothing() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        #expect(coordinator.crimeGold(of: Self.hold) > 0)
        #expect(coordinator.pendingReports.count == 1)

        world.dead = [Self.victim]
        coordinator.advanceReports(by: 0.5)
        #expect(coordinator.pendingReports.count == 1)
        coordinator.advanceReports(by: 20)

        #expect(coordinator.crimeGold(of: Self.hold) == 0)
        #expect(coordinator.pendingReports.isEmpty)
        #expect(coordinator.lastCrime.text.hasPrefix("Every witness died"))
        #expect(coordinator.takeCommands().contains(.showNotice("Last witness killed.")))
    }

    @Test func killingTheOnlyWitnessAfterTheWindowLeavesTheBounty() throws {
        let world = FakeCrimeSessionWorld()
        let recorder = StoryEventRecorder()
        let coordinator = try Self.coordinator(world, storyEvents: recorder)
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        let gold = coordinator.crimeGold(of: Self.hold)
        #expect(recorder.events("ADCR").isEmpty)

        coordinator.advanceReports(by: 10)
        coordinator.advanceReports(by: 15)
        #expect(recorder.events("ADCR").isEmpty)
        coordinator.advanceReports(by: 15)
        world.dead = [Self.victim]
        coordinator.advanceReports(by: 1)

        #expect(coordinator.pendingReports.isEmpty)
        #expect(coordinator.crimeGold(of: Self.hold) == gold)
        let final = recorder.events("ADCR")
        #expect(final.count == 1)
        #expect(final.first?.actor2 == .player)
        #expect(final.first?.value1 == Float(gold))
    }

    @Test func aGuardWitnessCanStillBeKilledInsideTheWindow() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world, witnesses: [Self.guardKey])
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        #expect(coordinator.pendingReports.count == 1)

        world.dead = [Self.guardKey]
        coordinator.advanceReports(by: 5)
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
    }

    @Test func aPausedGameDoesNotRunTheWindow() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        coordinator.reportAssault(on: Self.victim, wasHostile: false)
        for _ in 0 ..< 100 {
            coordinator.advanceReports(by: 0)
        }
        #expect(coordinator.pendingReports.first?.age == 0)
    }

    @Test func aWitnessThatDoesNotCareChargesNoAssault() throws {
        let world = FakeCrimeSessionWorld()
        let townsman = CrimeFixture.key(0x5F0)
        let tolerant = CrimeFixture.key(CrimeFixture.Factions.tolerant)
        let coordinator = try Self.coordinator(world, witnesses: [townsman])
        world.profiles[townsman] = ActorSocialProfile(
            key: townsman, memberships: ActorFactionState(), crimeFaction: tolerant
        )
        coordinator.reportAssault(on: Self.victim, wasHostile: false)

        #expect(coordinator.crimeGold(of: Self.hold) == 0)
        #expect(coordinator.crimeGold(of: tolerant) == 0)
    }

    @Test func aGuardAmongTheWitnessesTakesTheAssaultFirst() throws {
        let world = FakeCrimeSessionWorld()
        let townsman = CrimeFixture.key(0x5F0)
        let tolerant = CrimeFixture.key(CrimeFixture.Factions.tolerant)
        let coordinator = try Self.coordinator(world, witnesses: [townsman, Self.guardKey])
        world.profiles[townsman] = ActorSocialProfile(
            key: townsman, memberships: ActorFactionState(), crimeFaction: tolerant
        )
        coordinator.reportAssault(on: Self.victim, wasHostile: false)

        #expect(coordinator.crimeGold(of: tolerant) == 0)
        #expect(coordinator.crimeGold(of: Self.hold) > 0)
    }

    @Test func aWitnessWithNoCrimeFactionAddsNoBountyButMustStillDie() throws {
        let world = FakeCrimeSessionWorld()
        let dog = CrimeFixture.key(0x5F1)
        var witnesses = FixedCrimeWitnesses(watching: .player, by: [dog])
        witnesses.silent = [dog]
        let coordinator = try CrimeCoordinator(
            world: world,
            data: CrimeSessionData(
                runtime: CrimeFixture.runtime(),
                locations: CrimeFixture.locationStore(),
                pluginName: CrimeFixture.pluginName
            ),
            witnesses: witnesses,
            storyEvents: nil
        )
        world.currentCellLocation = Self.shop
        world.references = FakeCrimeReferences(cell: Self.shop)
        world.cellLinks[Self.shop] = FormID(CrimeFixture.Locations.shop)
        #expect(coordinator.reporter?.witnesses.witnesses(of: .player) == [dog])
        #expect(coordinator.reporter?.witnesses.isWitnessed(.player) == false)
    }

    /// The only watcher is kept off the stealth meter: the pick-up, the lock, and the beast
    /// change go unseen, and a theft from a container does not.
    @Test func aWatcherOffTheStealthMeterMissesThreeCrimes() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world, witnesses: [])
        let reporter = try #require(coordinator.reporter)
        var watchers = FixedCrimeWitnesses(watching: .player, by: [Self.guardKey])
        watchers.offStealthMeter = [Self.guardKey]
        reporter.witnesses = watchers
        let owner = ReferenceOwner.actor(Self.victim)
        let plate = CrimeFixture.key(0x5F2)
        let stack = (item: Items.sword, count: Int32(1))
        let unseen: [CrimeOutcome?] = [
            reporter.reportPickUpTheft(of: stack, from: plate, owner: owner, by: .player),
            reporter.reportTrespass(in: Self.shop, owner: owner, picksLock: true),
            reporter.reportWerewolfTransformation()
        ]
        #expect(unseen.allSatisfy { $0?.gold ?? 0 == 0 })
        #expect(reporter.reportTrespass(in: Self.shop, owner: owner).gold > 0)

        watchers.observers[.player] = [Self.guardKey, Self.victim]
        reporter.witnesses = watchers
        #expect(reporter.reportTrespass(in: Self.shop, owner: owner, picksLock: true).gold > 0)
        let test = StealthTestWitnesses(seeing: watchers)
        #expect(test.witnesses(of: .player) == [Self.guardKey, Self.victim])
        #expect(test.raisesAlarm(Self.guardKey))
        #expect(!NoCrimeWitnesses().isOffStealthMeter(Self.guardKey))
    }

    /// The first living member of the owning faction is the victim, once the detection level and
    /// the weight add up to more than 0. A container adds -1.
    @Test func aTheftIsChargedToTheCrimeFactionOfItsVictim() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world, witnesses: [Self.guardKey])
        let tolerant = CrimeFixture.key(CrimeFixture.Factions.tolerant)
        let shopkeepers = CrimeFixture.key(CrimeFixture.Factions.shopkeepers)
        world.living = [CrimeObserver(key: Self.victim, feet: .zero)]
        world.memberships[Self.victim] = CrimeFixture
            .state([(CrimeFixture.Factions.shopkeepers, 0)])
        world.profiles[Self.victim] = ActorSocialProfile(
            key: Self.victim, crimeFaction: tolerant
        )
        let reporter = try #require(coordinator.reporter)
        let owner = ReferenceOwner.faction(shopkeepers, requiredRank: 0)
        var watchers = FixedCrimeWitnesses(watching: .player, by: [Self.guardKey])
        func steal(at level: Float) -> CrimeOutcome {
            watchers.detection = level
            reporter.witnesses = watchers
            return reporter.reportContainerTheft(
                of: [StolenStack(item: Items.sword, count: 1)], from: .generated(78),
                owner: owner, by: .player
            )
        }
        #expect(steal(at: 2).refusal == .factionIgnoresKind, "the victim's own faction")
        let alone = steal(at: 1)
        #expect(alone.refusal == .noCrimeFaction, "the container's -1 leaves no victim")
    }

    @Test func ridingSomebodyElsesHorseIsATheftOfTheHorseValue() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world, witnesses: [Self.guardKey])
        let horse = ReferenceKey.generated(77)
        world.living = [CrimeObserver(key: Self.victim, feet: .zero)]
        world.memberships[Self.victim] = CrimeFixture
            .state([(CrimeFixture.Factions.shopkeepers, 0)])
        world.profiles[Self.victim] = ActorSocialProfile(key: Self.victim, crimeFaction: Self.hold)
        var watchers = FixedCrimeWitnesses(watching: .player, by: [Self.guardKey])
        watchers.detection = 10
        coordinator.reporter?.witnesses = watchers
        let owner = ReferenceOwner.faction(
            CrimeFixture.key(CrimeFixture.Factions.shopkeepers), requiredRank: 0
        )
        let outcome = coordinator.reporter?.reportHorseTheft(of: horse, owner: owner)
        #expect(CrimeSettings.vanilla.stolenHorseValue == 100)
        #expect(outcome?.gold ?? 0 > 0)
        #expect(coordinator.crimeGold(of: Self.hold) > 0)
    }
}

extension CrimeReportingTests {
    private static func jailedWorld() throws -> (FakeCrimeSessionWorld, FakeCrimeInventory) {
        let world = FakeCrimeSessionWorld()
        let inventory = try FakeCrimeInventory()
        try inventory.add(Items.gold, count: 50, to: .player)
        try inventory.add(Items.lockpick, count: 3, to: .player)
        try inventory.add(Items.sword, count: 1, to: .player)
        world.inventory = inventory
        world.jailCell = Self.jail
        world.lockpick = Items.lockpick
        world.gameSeconds = 0
        return (world, inventory)
    }

    @Test func aSentenceIsServedInTheCellAndGivesTheBelongingsBack() throws {
        let (world, inventory) = try Self.jailedWorld()
        let coordinator = try Self.coordinator(world)
        coordinator.reporter?.runtime.setCrimeGold(300, of: Self.hold)
        _ = coordinator.settleArrest(with: Self.hold, .jail())

        let stay = try #require(coordinator.jailStay)
        #expect(stay.sentenceDays == 3)
        #expect(world.gameSeconds == 0)
        #expect(inventory.counts[.player] == [Items.lockpick: 1])
        #expect(inventory.counts[Self.belongings]?[Items.sword] == 1)
        #expect(coordinator.crimeGold(of: Self.hold) == 0)

        world.currentCellLocation = Self.jail
        coordinator.advanceJail()
        #expect(coordinator.serveSentence())

        #expect(coordinator.jailStay == nil)
        #expect(world.gameSeconds == Double(3 * 86400))
        #expect(inventory.count(of: Items.lockpick, in: .player) == 3)
        #expect(inventory.goldCount(of: .player) == 50)
        #expect(world.leftJail == [Self.marker])
        #expect(world.lostProgress == [30])
        let commands = coordinator.takeCommands()
        #expect(commands.contains(.incrementStat("Times Jailed", by: 1)))
        #expect(commands.contains(.incrementStat("Days Jailed", by: 3)))
    }

    @Test func payingTheBountyRaisesAFineEvent() throws {
        let (world, _) = try Self.jailedWorld()
        let recorder = StoryEventRecorder()
        let coordinator = try Self.coordinator(world, storyEvents: recorder)
        coordinator.reporter?.runtime.setCrimeGold(40, of: Self.hold)
        _ = coordinator.settleArrest(with: Self.hold, .pay(removeStolen: false, goToJail: false))
        let fine = try #require(recorder.events("PFIN").first)
        #expect(fine.actor1 == .player)
        #expect(fine.value1 == 40)
    }

    @Test func aJailThatKeepsTheInventoryTakesNothing() throws {
        let (world, inventory) = try Self.jailedWorld()
        let coordinator = try Self.coordinator(world)
        coordinator.reporter?.runtime.setCrimeGold(300, of: Self.hold)
        _ = coordinator.settleArrest(with: Self.hold, .jail(removeInventory: false))

        let stay = try #require(coordinator.jailStay)
        #expect(stay.belongings == nil)
        #expect(inventory.count(of: Items.sword, in: .player) == 1)
        #expect(inventory.count(of: Items.lockpick, in: .player) == 3)
    }

    @Test func aQuestItemStaysWithThePlayerAndARealJailHidesIt() throws {
        let (world, inventory) = try Self.jailedWorld()
        world.questItemSet = [Items.sword]
        let coordinator = try Self.coordinator(world)
        coordinator.reporter?.runtime.setCrimeGold(300, of: Self.hold)
        _ = coordinator.settleArrest(with: Self.hold, .jail())

        let stay = try #require(coordinator.jailStay)
        #expect(stay.hidesQuestItems)
        #expect(stay.belongings != nil)
        #expect(inventory.count(of: Items.sword, in: .player) == 1)
        #expect(inventory.count(of: Items.lockpick, in: .player) == 1)
    }

    @Test func aJailThatIsNotRealLeavesQuestItemsShown() throws {
        let (world, _) = try Self.jailedWorld()
        let coordinator = try Self.coordinator(world)
        coordinator.reporter?.runtime.setCrimeGold(300, of: Self.hold)
        _ = coordinator.settleArrest(with: Self.hold, .jail(realJail: false))

        #expect(coordinator.jailStay?.hidesQuestItems == false)
        // The next stay is real again.
        coordinator.clearPrison()
        coordinator.reporter?.runtime.setCrimeGold(300, of: Self.hold)
        _ = coordinator.settleArrest(with: Self.hold, .jail())
        #expect(coordinator.jailStay?.hidesQuestItems == true)
    }

    @Test func aJailedPlayerCaughtPickpocketingEscapesInstead() throws {
        let (world, _) = try Self.jailedWorld()
        let coordinator = try Self.coordinator(world)
        let runtime = try #require(coordinator.reporter?.runtime)
        runtime.setCrimeGold(300, of: Self.hold)
        _ = coordinator.settleArrest(with: Self.hold, .jail())

        let outcome = coordinator.reporter?.reportPickpocket(of: Self.victim)

        #expect(outcome?.refusal == .countsAsEscape)
        #expect(coordinator.jailStay == nil)
        #expect(runtime.crimeCounts(of: Self.hold).escape == 1)
        #expect(runtime.crimeCounts(of: Self.hold).pickpocket == 0)
    }

    @Test func leavingTheCellIsAnEscapeThatOwesTheBountyAgain() throws {
        let (world, _) = try Self.jailedWorld()
        let recorder = StoryEventRecorder()
        let coordinator = try Self.coordinator(world, storyEvents: recorder)
        let runtime = try #require(coordinator.reporter?.runtime)
        runtime.setCrimeGold(300, of: Self.hold)
        _ = coordinator.settleArrest(with: Self.hold, .jail())
        world.currentCellLocation = Self.jail
        coordinator.advanceJail()
        #expect(coordinator.jailStay != nil)

        world.currentCellLocation = Self.shop
        coordinator.advanceJail()

        let escape = runtime.prices(of: Self.hold)?.escape ?? runtime.settings.defaultPrices.escape
        #expect(coordinator.jailStay == nil)
        #expect(coordinator.crimeGold(of: Self.hold) == 300 + escape)
        #expect(coordinator.reporter?.crimeGold(of: Self.hold, violent: true) == escape)
        #expect(runtime.crimeCounts(of: Self.hold).escape == 1)
        #expect(recorder.events("ESJA").count == 1)
        #expect(!coordinator.serveSentence())
    }

    @Test func withoutACellTheSentencePassesAtOnce() throws {
        let (world, _) = try Self.jailedWorld()
        world.jailCell = nil
        let coordinator = try Self.coordinator(world)
        coordinator.reporter?.runtime.setCrimeGold(300, of: Self.hold)
        _ = coordinator.settleArrest(with: Self.hold, .jail())

        #expect(coordinator.jailStay == nil)
        #expect(world.gameSeconds == Double(3 * 86400))
    }

    @Test func theStayBeginsInTheFirstCellAfterTheArrest() {
        var stay = JailStay(
            faction: Self.hold, nonViolentGold: 10, violentGold: 0, sentenceDays: 1,
            exteriorMarker: Self.marker, belongings: nil, outfit: [], arrestedIn: Self.shop
        )
        #expect(stay.step(playerCell: Self.shop) == .waiting)
        #expect(stay.step(playerCell: nil) == .waiting)
        #expect(stay.step(playerCell: Self.jail) == .arrived)
        #expect(stay.step(playerCell: Self.jail) == .waiting)
        #expect(stay.step(playerCell: Self.shop) == .escaped)
    }
}

struct TrespassWatchTests {
    @Test func theOwnerWaitsTheWarningTimerAfterALateWarning() {
        var settings = CrimeSettings()
        settings.trespassGraceSeconds = 10
        settings.trespassWarnings = 2
        settings.trespassCallGuardsSeconds = 5
        var watch = TrespassWatch()
        #expect(watch.step(seconds: 0, seen: true, offLimits: false, settings: settings)
            == .warn(remaining: 10))
        #expect(watch.step(seconds: 6, seen: true, offLimits: false, settings: settings)
            == .warn(remaining: 5))
        #expect(watch.step(seconds: 4, seen: true, offLimits: false, settings: settings) == .none)
        #expect(watch.step(seconds: 1, seen: true, offLimits: false, settings: settings) == .charge)
    }

    @Test func theWarningTimerSpacesTwoWarnings() {
        var settings = CrimeSettings()
        settings.trespassGraceSeconds = 10
        settings.trespassWarnings = 2
        settings.trespassWarningInterval = 8
        var watch = TrespassWatch()
        _ = watch.step(seconds: 0, seen: true, offLimits: false, settings: settings)
        #expect(watch.step(seconds: 6, seen: true, offLimits: false, settings: settings) == .none)
        #expect(watch.step(seconds: 2, seen: true, offLimits: false, settings: settings)
            == .warn(remaining: 5))
    }

    @Test func aWarningTimerPastTheGraceLeavesOneWarning() {
        var settings = CrimeSettings()
        settings.trespassGraceSeconds = 10
        settings.trespassWarnings = 3
        settings.trespassWarningInterval = 12
        var watch = TrespassWatch()
        _ = watch.step(seconds: 0, seen: true, offLimits: false, settings: settings)
        #expect(watch.step(seconds: 9, seen: true, offLimits: false, settings: settings) == .none)
        #expect(watch.warnings == 1)
    }
}
