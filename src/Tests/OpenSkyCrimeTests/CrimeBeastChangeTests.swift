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

    /// The first witness is a friend, so the second calls the crime, for the place's faction.
    @Test func aFriendSaysNothingAndThePlacesFactionAnswers() throws {
        let coordinator = try coordinator()
        world.favourTerms[Self.first] = Self.terms(rank: 1)
        #expect(change(coordinator)?.faction == Self.hold)
    }

    @Test func aFactionThatIgnoresWerewolvesKeepsItsMembersQuiet() throws {
        let coordinator = try coordinator()
        world.memberships[Self.first] = CrimeFixture.state([(Self.companions, 0)])
        #expect(change(coordinator)?.faction == Self.hold)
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
