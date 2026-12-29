// The actor a story event names for an owner
// (docs/skyrim/quests/story-manager.md#items-the-player-gets-and-drops).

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
struct CrimeStoryActorTests {
    private static let guild = CrimeFixture.Factions.tolerant
    /// The base whose own record puts it in the guild.
    private static let member: UInt32 = 0x70
    private static let outsider: UInt32 = 0x71
    /// The base with the Unique flag.
    private static let loner: UInt32 = 0x73

    private let world = FakeCrimeSessionWorld()

    private func coordinator(_ placed: [(id: UInt32, base: UInt32)]) throws -> CrimeCoordinator {
        let references = FakeCrimeReferences(cell: .interior(FormID(0x900)))
        references.entries = try placed.map { try Self.entry($0.id, base: $0.base) }
        world.references = references
        var runtime = try CrimeFixture.runtime()
        runtime.authoredFactions = try Self.authored()
        return try CrimeCoordinator(
            world: world,
            data: CrimeSessionData(
                runtime: runtime, locations: CrimeFixture.locationStore(),
                pluginName: CrimeFixture.pluginName
            ),
            witnesses: FixedCrimeWitnesses(watching: .player, by: []), storyEvents: nil
        )
    }

    private func actor(
        of owner: ReferenceOwner, in placed: [(id: UInt32, base: UInt32)]
    ) throws -> ReferenceKey? {
        let coordinator = try coordinator(placed)
        return withExtendedLifetime(coordinator) { coordinator.reporter?.storyActor(of: owner) }
    }

    private static let faction = ReferenceOwner.faction(CrimeFixture.key(guild), requiredRank: 0)

    @Test func anActorOwnerIsItsFirstPlacedActor() throws {
        let owner = ReferenceOwner.actor(CrimeFixture.key(Self.outsider))
        let placed = [(id: UInt32(0x702), base: Self.outsider), (0x701, Self.outsider)]
        #expect(try actor(of: owner, in: placed) == CrimeFixture.key(0x701))
        #expect(try actor(of: owner, in: [(0x700, Self.member)]) == nil)
    }

    @Test func aFactionOwnerIsItsFirstAwakeAuthoredMember() throws {
        let placed = [
            (id: UInt32(0x700), base: Self.outsider), (0x701, Self.member),
            (0x702, Self.member), (0x703, Self.member)
        ]
        #expect(try actor(of: Self.faction, in: placed) == CrimeFixture.key(0x701))
        world.dead = [CrimeFixture.key(0x701)]
        world.unconscious = [CrimeFixture.key(0x702)]
        #expect(try actor(of: Self.faction, in: placed) == CrimeFixture.key(0x703))
    }

    /// Without an authored member, a unique actor that joined in play answers, dead or not.
    @Test func aUniqueActorOfTheFactionAnswersNext() throws {
        let joined = CrimeFixture.key(0x701)
        let placed = [(id: UInt32(0x700), base: UInt32(0x72)), (0x701, Self.outsider)]
        world.memberships[joined] = CrimeFixture.state([(Self.guild, 0)])
        #expect(try actor(of: Self.faction, in: placed) == nil)
        world.favourTerms[joined] = CrimeFavourTerms(
            witnessIsUnique: true, rank: 0, speech: 0, targetFavourCost: 0
        )
        world.dead = [joined]
        #expect(try actor(of: Self.faction, in: placed) == joined)
    }

    @Test func aFurtherActorOfTheSameBaseIsNamedByTheFirst() throws {
        let coordinator = try coordinator([(0x701, Self.member), (0x702, Self.member)])
        try withExtendedLifetime(coordinator) {
            let reporter = try #require(coordinator.reporter)
            #expect(reporter.storyActor(sharingBaseOf: CrimeFixture.key(0x702))
                == CrimeFixture.key(0x701))
            #expect(reporter.storyActor(sharingBaseOf: CrimeFixture.key(0x799)) == nil)
        }
    }

    /// Only a unique owner that is somewhere is the victim of a theft that no loaded owner minds.
    @Test func aUniqueOwnerIsTheVictimOfATheft() throws {
        let event = CrimeEvent(kind: .theft, perpetrator: .player)
        func victim(
            of base: UInt32, in placed: [(id: UInt32, base: UInt32)]
        ) throws -> ReferenceKey? {
            let coordinator = try coordinator(placed)
            let owner = ReferenceOwner.actor(CrimeFixture.key(base))
            return withExtendedLifetime(coordinator) {
                coordinator.owners.theftVictim(of: event, owner: owner, ownersCount: false)?.key
            }
        }
        let placed = [(id: UInt32(0x701), base: Self.loner), (0x702, Self.member)]
        #expect(try victim(of: Self.loner, in: placed) == CrimeFixture.key(0x701))
        #expect(try victim(of: Self.loner, in: []) == nil)
        #expect(try victim(of: Self.member, in: placed) == nil)
    }

    private static func entry(_ objectID: UInt32, base: UInt32) throws -> RuntimeReferenceEntry {
        let fields = ESMFixture.field("NAME", ESMFixture.u32(base))
            + ESMFixture.field("DATA", Data(count: 24))
        let actor = try PlacedActor(record: ESMFixture.parseRecord(ESMFixture.record(
            "ACHR", formID: objectID, data: fields
        )))
        return RuntimeReferenceEntry(
            key: CrimeFixture.key(objectID), formID: FormID(objectID), isPersistent: true,
            record: .actor(actor)
        )
    }

    private static func authored() throws -> AuthoredFactions {
        let base = try FactionFixture.actorBase(
            formID: member, editorID: "Member", factions: [(guild, 0)]
        )
        let unique = try ActorBase(
            record: ESMFixture.parseRecord(FactionFixture.actor(
                formID: loner, editorID: "Loner", flags: 0x20
            )),
            localized: false
        )
        return AuthoredFactions(
            baselines: ActorFactionBaselineResolver(templates: ActorTemplateResolver(
                actors: [member: base, loner: unique], leveledActors: [:]
            )),
            pluginName: CrimeFixture.pluginName
        )
    }
}
