// The crimes a script reports (docs/skyrim/crime/script-alarms.md).

import Foundation
import OpenSkyConditions
@testable import OpenSkyCrime
import OpenSkyCrimeFixtures
@testable import OpenSkyCrimeInterface
@testable import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldState
import Testing

@MainActor
struct CrimeScriptAlarmTests {
    private static let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
    private static let tolerant = CrimeFixture.key(CrimeFixture.Factions.tolerant)
    private static let street = CellSceneLocation.interior(FormID(0x900))
    private static let actor = CrimeFixture.key(0x701)
    private static let witness = CrimeFixture.key(0x702)
    /// The `NPC_` record of each placed actor. The first is a member of the tolerant faction.
    private static let member: UInt32 = 0x70
    private static let other: UInt32 = 0x71

    private let world = FakeCrimeSessionWorld()
    private let stories = StoryEventRecorder()

    private func coordinator(detecting: [ReferenceKey]) throws -> CrimeCoordinator {
        let references = FakeCrimeReferences(cell: Self.street)
        references.entries = try [
            CrimeStoryActorTests.entry(0x701, base: Self.other),
            CrimeStoryActorTests.entry(0x702, base: Self.member)
        ]
        world.references = references
        world.playerFeet = .zero
        world.living = [
            CrimeObserver(key: Self.actor, feet: SIMD3(200, 0, 0)),
            CrimeObserver(key: Self.witness, feet: SIMD3(300, 0, 0))
        ]
        world.cellLinks[Self.street] = FormID(CrimeFixture.Locations.shop)
        for key in [Self.actor, Self.witness] where world.profiles[key] == nil {
            world.profiles[key] = ActorSocialProfile(key: key, crimeFaction: Self.hold)
        }
        var runtime = try CrimeFixture.runtime()
        runtime.authoredFactions = try CrimeStoryActorTests.authored()
        var watchers = FixedCrimeWitnesses(watching: .player, by: detecting)
        watchers.detection = detecting.isEmpty ? nil : 10
        return try CrimeCoordinator(
            world: world,
            data: CrimeSessionData(
                runtime: runtime, locations: CrimeFixture.locationStore(),
                pluginName: CrimeFixture.pluginName
            ),
            witnesses: watchers, storyEvents: stories
        )
    }

    private static func hasNotice(_ commands: [CrimeCommand]) -> Bool {
        commands.contains {
            if case .showNotice = $0 {
                true
            } else {
                false
            }
        }
    }

    // MARK: - Assault

    @Test func aSeenAssaultAlarmIsAFullCrime() throws {
        let coordinator = try coordinator(detecting: [Self.actor, Self.witness])
        #expect(coordinator.sendAssaultAlarm(from: Self.actor))

        #expect(coordinator.crimeGold(of: Self.hold) == 40)
        #expect(coordinator.pendingReports.map(\.witnesses) == [[Self.actor, Self.witness]])
        #expect(coordinator.isAngry(Self.actor))
        #expect(stories.events.map(\.event.description) == ["ASSU"])
        let commands = coordinator.takeCommands()
        #expect(Self.hasNotice(commands))
        #expect(commands.contains(.incrementStat("Assaults", by: 1)))
        #expect(commands.contains(.sayTopic("ASSA", by: Self.actor)))
    }

    /// The crime is made and the actor fights, but nobody reports it.
    @Test func anUnseenAssaultAlarmCostsNothing() throws {
        let coordinator = try coordinator(detecting: [])
        #expect(coordinator.sendAssaultAlarm(from: Self.actor))
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
        #expect(!coordinator.isAngry(Self.actor))
        #expect(stories.events.map(\.event.description) == ["ASSU"])
        let commands = coordinator.takeCommands()
        #expect(!commands.contains(.incrementStat("Assaults", by: 1)))
        #expect(commands.contains(.sayTopic("ASSA", by: Self.actor)))
    }

    /// An actor with no crime faction charges nobody. The statistic still goes up.
    @Test func theFactionOfThePlaceIsNotCharged() throws {
        world.profiles[Self.actor] = ActorSocialProfile(key: Self.actor)
        let coordinator = try coordinator(detecting: [Self.actor, Self.witness])
        #expect(coordinator.sendAssaultAlarm(from: Self.actor))
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
        #expect(coordinator.takeCommands().contains(.incrementStat("Assaults", by: 1)))
    }

    @Test func aSimpleActorTellsNoStory() throws {
        var terms = CrimeFavourTerms(
            witnessIsUnique: false,
            rank: 0,
            speech: 0,
            targetFavourCost: 0
        )
        terms.witnessIsSimple = true
        world.favourTerms[Self.actor] = terms
        let coordinator = try coordinator(detecting: [Self.actor])
        #expect(coordinator.sendAssaultAlarm(from: Self.actor))
        #expect(stories.events.isEmpty)
        #expect(coordinator.crimeGold(of: Self.hold) == 40)
    }

    @Test func someAssaultAlarmsMakeNoCrime() throws {
        let coordinator = try coordinator(detecting: [Self.actor])
        coordinator.reporter?.setReportsPlayerCrimes(false)
        #expect(coordinator.sendAssaultAlarm(from: Self.actor))
        coordinator.reporter?.setReportsPlayerCrimes(true)

        world.killMoves = [Self.actor]
        #expect(coordinator.sendAssaultAlarm(from: Self.actor))
        world.killMoves = []

        // A faction of the actor protects its members: angry, and no crime.
        world.memberships[Self.actor] = CrimeFixture.state([(CrimeFixture.Factions.tolerant, 0)])
        #expect(coordinator.sendAssaultAlarm(from: Self.actor))
        #expect(coordinator.isAngry(Self.actor))

        // Angry means hostile, so a further alarm is no crime either.
        world.memberships[Self.actor] = nil
        #expect(coordinator.sendAssaultAlarm(from: Self.actor))
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
        #expect(stories.events.isEmpty)
    }

    @Test func aGuardATeammateAndTheUnconsciousGetNoOrder() throws {
        world.profiles[Self.witness] = ActorSocialProfile(
            key: Self.witness,
            memberships: CrimeFixture.state([(CrimeFixture.Factions.guards, 0)]),
            crimeFaction: Self.hold
        )
        let coordinator = try coordinator(detecting: [Self.witness])
        #expect(!coordinator.sendAssaultAlarm(from: Self.witness))
        #expect(coordinator.crimeGold(of: Self.hold) == 40)
        world.teammates = [Self.actor]
        #expect(!coordinator.sendAssaultAlarm(from: Self.actor))
        world.teammates = []
        world.unconscious = [Self.actor]
        #expect(!coordinator.sendAssaultAlarm(from: Self.actor))
    }

    /// The record decides the membership, and the member must detect the player from nearby.
    @Test func theFactionAlarmPicksAMemberThatDetectsThePlayer() throws {
        let seen = try coordinator(detecting: [Self.actor, Self.witness])
        #expect(seen.assaultAlarmMember(of: Self.tolerant) == Self.witness)
        #expect(seen.assaultAlarmMember(of: Self.hold) == nil)
        world.living = [CrimeObserver(key: Self.witness, feet: SIMD3(10000, 0, 0))]
        #expect(seen.assaultAlarmMember(of: Self.tolerant) == nil)
        let unseen = try coordinator(detecting: [Self.actor])
        #expect(unseen.assaultAlarmMember(of: Self.tolerant) == nil)
    }

    // MARK: - Trespass

    /// The caller is a witness without detecting the player, but runs no alarm then.
    @Test func aTrespassAlarmNeedsNobodyThatDetects() throws {
        let coordinator = try coordinator(detecting: [])
        coordinator.sendTrespassAlarm(from: Self.actor, against: .player)
        #expect(coordinator.crimeGold(of: Self.hold) == 5)
        #expect(coordinator.pendingReports.map(\.witnesses) == [[Self.actor]])
        #expect(coordinator.alarm.witnesses.isEmpty)
        #expect(stories.events.map(\.event.description) == ["TRES"])
        let commands = coordinator.takeCommands()
        #expect(Self.hasNotice(commands))
        #expect(!commands.contains(.incrementStat("Trespasses", by: 1)))
    }

    @Test func aTrespassAlarmAnswersToThePlayerAndItsTeammates() throws {
        let coordinator = try coordinator(detecting: [])
        coordinator.sendTrespassAlarm(from: Self.actor, against: Self.witness)
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
        #expect(stories.events.isEmpty)
        world.teammates = [Self.witness]
        coordinator.sendTrespassAlarm(from: Self.actor, against: Self.witness)
        #expect(coordinator.crimeGold(of: Self.hold) == 5)
    }

    /// Without a loaded copy of the actor nobody is charged, but the story event goes out.
    @Test func anActorThatIsNotLoadedChargesNobody() throws {
        let coordinator = try coordinator(detecting: [])
        coordinator.sendTrespassAlarm(from: CrimeFixture.key(0x7FF), against: .player)
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
        #expect(stories.events.map(\.event.description) == ["TRES"])
    }

    // MARK: - Theft

    private static func ring(count: Int32 = 1) -> AlarmedObject {
        AlarmedObject(
            reference: CrimeFixture.key(0x7B0),
            stack: StolenStack(item: FormID(0x7A0), count: count)
        )
    }

    private func ownedByAMember(_ coordinator: CrimeCoordinator) {
        coordinator.scriptedOwner = { _ in
            .some(.faction(CrimeFixture.key(CrimeFixture.Factions.shopkeepers), requiredRank: 0))
        }
        world.memberships[Self.actor] = CrimeFixture
            .state([(CrimeFixture.Factions.shopkeepers, 0)])
    }

    @Test func aStealAlarmChargesTheStack() throws {
        world.itemValues[FormID(0x7A0)] = 30
        let coordinator = try coordinator(detecting: [Self.actor])
        ownedByAMember(coordinator)
        coordinator.sendStealAlarm(of: Self.ring(count: 2), by: Self.witness)
        #expect(coordinator.crimeGold(of: Self.hold) == 0, "an NPC's theft is no crime")
        coordinator.sendStealAlarm(of: Self.ring(count: 2), by: .player)
        #expect(coordinator.crimeGold(of: Self.hold) == 30, "half of 60")
        #expect(coordinator.alarm.witnesses[Self.actor] != nil)
        #expect(!coordinator.takeCommands().contains(.incrementStat("Items Stolen", by: 2)))
    }

    @Test func aStealAlarmOnAHorseCountsAHorse() throws {
        let coordinator = try coordinator(detecting: [Self.actor])
        ownedByAMember(coordinator)
        coordinator.sendStealAlarm(
            of: AlarmedObject(reference: CrimeFixture.key(0x7B1), stack: nil), by: .player
        )
        #expect(coordinator.crimeGold(of: Self.hold) > 0)
        #expect(coordinator.takeCommands().contains(.incrementStat("Horses Stolen", by: 1)))
    }

    /// Nobody detects the thief, so the value goes to the total of the place.
    @Test func anUnseenStealAlarmOnlyAddsToTheTotal() throws {
        let coordinator = try coordinator(detecting: [])
        ownedByAMember(coordinator)
        coordinator.sendStealAlarm(of: Self.ring(), by: .player)
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
        #expect(coordinator.takeCommands()
            .contains(.stoleFromFaction(Self.hold, value: 1, witnessed: false)))
    }

    // MARK: - The alarm

    /// A witness of another faction that does not care about the crime gets no alarm.
    @Test func aWitnessThatDoesNotCareGetsNoAlarm() throws {
        world.profiles[Self.witness] = ActorSocialProfile(
            key: Self.witness, crimeFaction: Self.tolerant
        )
        let coordinator = try coordinator(detecting: [Self.actor, Self.witness])
        coordinator.sendTrespassAlarm(from: Self.actor, against: .player)
        #expect(coordinator.alarm.witnesses[Self.actor] != nil)
        #expect(coordinator.alarm.witnesses[Self.witness] == nil)
    }

    /// Only the place of the caller changes. The rest is what the witnesses are in play.
    @Test func theCallerComesBeforeTheOthersThatDetect() {
        var seeing = FixedCrimeWitnesses(watching: .player, by: [Self.witness, Self.actor])
        seeing.silent = [Self.actor]
        seeing.offStealthMeter = [Self.witness]
        let source = CallerWitnesses(seeing: seeing, caller: Self.actor)
        #expect(source.witnesses(of: .player) == [Self.actor, Self.witness])
        #expect(!source.raisesAlarm(Self.actor))
        #expect(source.raisesAlarm(Self.witness))
        #expect(source.isOffStealthMeter(Self.witness))
        #expect(!source.isOffStealthMeter(Self.actor))
    }
}
