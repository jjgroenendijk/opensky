// Who reports a beast change, and which crime faction it is charged to
// (docs/skyrim/actors/beast-forms.md#the-crime).

import Foundation
@testable import OpenSkyCrime
import OpenSkyCrimeFixtures
@testable import OpenSkyCrimeInterface
@testable import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldState
import Testing

@MainActor
struct CrimeBeastChangeTests {
    private static let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
    private static let tolerant = CrimeFixture.key(CrimeFixture.Factions.tolerant)
    private static let companions: UInt32 = 0x20
    private static let street = CellSceneLocation.interior(FormID(0x900))
    private static let first = CrimeFixture.key(0x700)
    private static let second = CrimeFixture.key(0x701)

    private let world = FakeCrimeSessionWorld()

    /// The fixture's hold and tolerant faction, and a faction that ignores werewolves.
    private static func factions() throws -> FactionStore {
        let tracks = CrimeFixture.Flags.tracksCrime
        var data = ESMFixture.tes4()
        data += ESMFixture.topGroup(
            "FACT",
            contents: CrimeFixture.faction(CrimeFixture.Factions.hold, "Hold", flags: tracks)
                + CrimeFixture.faction(CrimeFixture.Factions.tolerant, "Tolerant", flags: tracks)
                + CrimeFixture.faction(
                    companions, "Companions", flags: Faction.Flags.ignoreWerewolf.rawValue
                )
        )
        return try FactionStore(plugins: [(CrimeFixture.pluginName, ESMFile(data: data))])
    }

    /// Two witnesses in a street of the hold: the first of the tolerant faction, the
    /// second of no crime faction.
    private func coordinator() throws -> CrimeCoordinator {
        world.references = FakeCrimeReferences(cell: Self.street)
        world.cellLinks[Self.street] = FormID(CrimeFixture.Locations.shop)
        world.profiles[Self.first] = ActorSocialProfile(
            key: Self.first, crimeFaction: Self.tolerant
        )
        world.profiles[Self.second] = ActorSocialProfile(key: Self.second)
        return try CrimeCoordinator(
            world: world,
            data: CrimeSessionData(
                runtime: CrimeRuntime(store: WorldStateStore(), factions: Self.factions()),
                locations: CrimeFixture.locationStore(),
                pluginName: CrimeFixture.pluginName
            ),
            witnesses: FixedCrimeWitnesses(watching: .player, by: [Self.first, Self.second]),
            storyEvents: nil
        )
    }

    /// The reporter holds its world weakly, so the coordinator must outlive the call.
    private func change(_ coordinator: CrimeCoordinator) -> CrimeOutcome? {
        withExtendedLifetime(coordinator) {
            coordinator.reporter?.reportWerewolfTransformation()
        }
    }

    private static func terms(
        rank: Int8, unique: Bool = true, hasAI: Bool = true
    ) -> CrimeFavourTerms {
        var terms = CrimeFavourTerms(
            witnessIsUnique: unique, rank: rank, speech: 100, targetFavourCost: 0
        )
        terms.witnessHasAI = hasAI
        return terms
    }

    /// Only the first witness's faction charges, and a second change charges again.
    @Test func eachSeenChangeChargesTheFirstWitnesssFaction() throws {
        let coordinator = try coordinator()
        let outcome = change(coordinator)
        #expect(outcome?.faction == Self.tolerant)
        #expect(outcome?.gold == 1000)
        #expect(change(coordinator)?.gold == 1000)
        #expect(coordinator.crimeGold(of: Self.tolerant) == 2000)
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
    }

    /// The first witness is a friend, so the second calls the crime. It has no crime faction
    /// and no owner, so nobody charges it. The place's faction is not asked.
    @Test func aWitnessWithoutACrimeFactionChargesNobody() throws {
        let coordinator = try coordinator()
        world.favourTerms[Self.first] = Self.terms(rank: 1)
        let outcome = try #require(change(coordinator))
        #expect(outcome.faction == nil)
        #expect(outcome.gold == 0)
        #expect(coordinator.crimeGold(of: Self.hold) == 0)
    }

    /// Places the second witness with `owner` as its `XOWN`, beside other actors.
    private func place(ownedBy owner: UInt32, others: [(id: UInt32, base: UInt32)] = []) throws {
        world.favourTerms[Self.first] = Self.terms(rank: 1)
        let references = FakeCrimeReferences(cell: Self.street)
        references.entries = try [Self.entry(0x701, base: 0x70, owner: owner)]
            + others.map { try Self.entry($0.id, base: $0.base) }
        world.references = references
    }

    private static func entry(
        _ objectID: UInt32, base: UInt32, owner: UInt32? = nil
    ) throws -> RuntimeReferenceEntry {
        var fields = ESMFixture.field("NAME", ESMFixture.u32(base))
            + ESMFixture.field("DATA", Data(count: 24))
        if let owner {
            fields += ESMFixture.field("XOWN", ESMFixture.u32(owner))
        }
        let actor = try PlacedActor(record: ESMFixture.parseRecord(ESMFixture.record(
            "ACHR", formID: objectID, data: fields
        )))
        return RuntimeReferenceEntry(
            key: CrimeFixture.key(objectID), formID: FormID(objectID), isPersistent: true,
            record: .actor(actor)
        )
    }

    /// The witness belongs to a faction. Of its members near the player, the first one in the
    /// game's list names the crime faction, not the nearest one.
    @Test func aFactionThatOwnsTheWitnessAnswersThroughItsFirstMemberNear() throws {
        let coordinator = try coordinator()
        try place(
            ownedBy: Self.companions, others: [(id: 0x710, base: 0x72), (id: 0x711, base: 0x73)]
        )
        world.playerFeet = .zero
        for (id, distance, faction) in [
            (UInt32(0x710), Float(300), Self.tolerant), (0x711, 100, Self.hold)
        ] {
            let member = CrimeFixture.key(id)
            world.living.append(CrimeObserver(key: member, feet: SIMD3(distance, 0, 0)))
            world.memberships[member] = CrimeFixture.state([(Self.companions, 0)])
            world.profiles[member] = ActorSocialProfile(key: member, crimeFaction: faction)
        }
        #expect(change(coordinator)?.faction == Self.tolerant)
        world.living = []
        #expect(change(coordinator)?.faction == nil)
    }

    @Test func anActorThatOwnsTheWitnessAnswersWithItsOwnCrimeFaction() throws {
        let coordinator = try coordinator()
        try place(ownedBy: 0x71, others: [(id: 0x712, base: 0x71)])
        #expect(change(coordinator)?.faction == nil)
        let owner = CrimeFixture.key(0x712)
        world.profiles[owner] = ActorSocialProfile(key: owner, crimeFaction: Self.hold)
        #expect(change(coordinator)?.faction == Self.hold)
    }

    @Test func aFactionThatIgnoresWerewolvesKeepsItsMembersQuiet() throws {
        let coordinator = try coordinator()
        world.memberships[Self.first] = CrimeFixture.state([(Self.companions, 0)])
        #expect(change(coordinator)?.faction == nil)
        world.memberships[Self.second] = CrimeFixture.state([(Self.companions, 0)])
        #expect(change(coordinator) == nil)
    }

    @Test func onlyAUniqueFriendOrAnActorWithoutAIIgnoresTheChange() {
        #expect(CrimeFavourTest.ignoresBeastChange(Self.terms(rank: 1)))
        #expect(!CrimeFavourTest.ignoresBeastChange(Self.terms(rank: 0)))
        #expect(!CrimeFavourTest.ignoresBeastChange(Self.terms(rank: 4, unique: false)))
        #expect(CrimeFavourTest.ignoresBeastChange(Self.terms(rank: -4, hasAI: false)))
    }
}
