// Who owns a cell and who may stay in it: a script's owner on any cell, the encounter
// zone's owner, and the friends of the owner (docs/skyrim/crime/bounty.md#trespass).

import Foundation
@testable import OpenSkyCrime
import OpenSkyCrimeFixtures
@testable import OpenSkyCrimeInterface
@testable import OpenSkyFactionsInterface
@testable import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct CellEntryTests {
    private static let yard = CellSceneLocation.exterior(CellCoordinate(x: 1, y: 2))
    private static let home = CellSceneLocation.interior(FormID(0x900))
    private static let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
    private static let family = CrimeFixture.key(CrimeFixture.Factions.shopkeepers)
    private static let ownerBase: UInt32 = 0x710
    private static let playerBase: UInt32 = 0x7

    private let world = FakeCrimeSessionWorld()
    private let store = WorldStateStore()
    private let references = FakeCrimeReferences(cell: Self.home)

    private func makeCoordinator(
        at location: CellSceneLocation = Self.home, relationships: [Data] = [],
        zones: [Data] = []
    ) throws -> CrimeCoordinator {
        world.currentCellLocation = location
        world.references = references
        let friends = try RelationshipStore(plugins: [(
            CrimeFixture.pluginName, RelationshipFixture.plugin(relationships: relationships)
        )])
        let owners = try EncounterZoneStore(plugins: [(
            CrimeFixture.pluginName, ESMFixture.plugin(records: zones)
        )])
        return try CrimeCoordinator(
            world: world,
            data: CrimeSessionData(
                runtime: CrimeFixture.runtime(store: store), locations: nil,
                pluginName: CrimeFixture.pluginName, encounterZones: owners,
                relationships: friends
            ),
            witnesses: nil, storyEvents: nil
        )
    }

    private func isTrespassing(_ coordinator: CrimeCoordinator) -> Bool {
        coordinator.advanceTrespass(by: 0)
        return coordinator.isPlayerTrespassing
    }

    @Test func aScriptsOwnerCountsOnAnExteriorCell() throws {
        let coordinator = try makeCoordinator(at: Self.yard)
        world.cellRecords[Self.yard] = FormID(0x901)
        #expect(!isTrespassing(coordinator))
        coordinator.scriptedOwner = { key in
            key == CrimeFixture.key(0x901) ? .some(.faction(Self.hold, requiredRank: 0)) : nil
        }
        #expect(isTrespassing(coordinator))
    }

    @Test func aCellWithNoOwnerTakesItsZones() throws {
        let zone = FormID(0x880)
        var data = Data()
        data.appendUInt32(CrimeFixture.Factions.hold)
        data.appendUInt32(0)
        data.append(contentsOf: [0, 1, 0, 0])
        let coordinator = try makeCoordinator(zones: [
            ESMFixture.record("ECZN", formID: zone.rawValue, data: ESMFixture.field("DATA", data))
        ])
        #expect(!isTrespassing(coordinator))
        world.cellZones[Self.home] = zone
        #expect(isTrespassing(coordinator))
        world.memberships[.player] = CrimeFixture.state([(CrimeFixture.Factions.hold, 0)])
        #expect(!isTrespassing(coordinator))
    }

    /// The owner's `RELA` with the player's record answers until a script sets a rank. The
    /// owner need not be loaded.
    @Test func anAuthoredFriendMayStayUntilAScriptEndsIt() throws {
        world.cellOwners[Self.home] = RecordOwnership(owner: FormID(Self.ownerBase))
        let friend = RelationshipFixture.record(
            formID: 0x7F0, editorID: "Friends",
            body: RelationshipFixture.data(parent: Self.playerBase, child: Self.ownerBase, rank: 3)
        )
        #expect(try isTrespassing(makeCoordinator()))
        let coordinator = try makeCoordinator(relationships: [friend])
        #expect(!isTrespassing(coordinator))

        let owner = try Self.actor(0x711)
        references.placements[owner.key] = PluginPlacement(entry: owner, home: Self.home)
        store.set(ActorRelationshipState().setting(0, toward: owner.key), for: .player, in: nil)
        #expect(isTrespassing(coordinator))
    }

    @Test func aFactionsCellAsksItsRankOrAFriendAScriptMade() throws {
        world.cellOwners[Self.home] = RecordOwnership(
            owner: FormID(CrimeFixture.Factions.shopkeepers), requiredRank: 2
        )
        let coordinator = try makeCoordinator()
        world.memberships[.player] = CrimeFixture.state([(CrimeFixture.Factions.shopkeepers, 1)])
        #expect(isTrespassing(coordinator))
        world.memberships[.player] = CrimeFixture.state([(CrimeFixture.Factions.shopkeepers, 2)])
        #expect(!isTrespassing(coordinator))

        world.memberships[.player] = nil
        let friend = CrimeFixture.key(CrimeFixture.Actors.resident)
        world.memberships[friend] = CrimeFixture.state([(CrimeFixture.Factions.shopkeepers, 0)])
        #expect(isTrespassing(coordinator))
        store.set(ActorRelationshipState().setting(1, toward: friend), for: .player, in: nil)
        #expect(!isTrespassing(coordinator))
    }

    /// The owner of the cell it stands in does not count.
    @Test func onlyTheOwnerOnTheReferenceItselfOwnsIt() throws {
        let owner = try Self.actor(0x711)
        let horse = CrimeFixture.key(0x712)
        references.entries = [owner]
        let coordinator = try makeCoordinator()
        world.cellOwners[Self.home] = RecordOwnership(owner: FormID(Self.ownerBase))
        #expect(!coordinator.owns(owner.key, horse))
        coordinator.scriptedOwner = { key in
            key == horse ? .some(.actor(CrimeFixture.key(Self.ownerBase))) : nil
        }
        #expect(coordinator.owns(owner.key, horse))
        #expect(!coordinator.owns(.player, horse))
    }

    @Test func aCellIsItsOwnersBaseOrAFactionMembersOfTheRank() throws {
        let owner = try Self.actor(0x711)
        references.entries = [owner]
        let coordinator = try makeCoordinator()
        #expect(coordinator.ownedCell(of: owner.key) == nil, "no owner")
        world.cellOwners[Self.home] = RecordOwnership(owner: FormID(Self.ownerBase))
        #expect(coordinator.ownedCell(of: owner.key) == Self.home)
        world.cellOwners[Self.home] = RecordOwnership(
            owner: FormID(CrimeFixture.Factions.shopkeepers), requiredRank: 2
        )
        world.memberships[owner.key] = CrimeFixture.state(
            [(CrimeFixture.Factions.shopkeepers, 1)]
        )
        #expect(coordinator.ownedCell(of: owner.key) == nil)
        world.memberships[owner.key] = CrimeFixture.state(
            [(CrimeFixture.Factions.shopkeepers, 2)]
        )
        #expect(coordinator.ownedCell(of: owner.key) == Self.home)
    }

    /// A guest that somebody owns may be where its owner may be.
    @Test func anOwnedActorMayStayWithItsOwner() throws {
        let cell = FormID(0x900)
        let servant = try Self.actor(0x712, base: 0x720, owner: Self.ownerBase)
        let member = try Self.actor(0x713, base: 0x721, owner: CrimeFixture.Factions.shopkeepers)
        references.entries = [servant, member]
        let coordinator = try makeCoordinator()
        #expect(!coordinator.isOwnerOrFriend(servant.key, ofInterior: cell), "no owner")

        world.cellOwners[Self.home] = RecordOwnership(owner: FormID(Self.ownerBase))
        #expect(coordinator.isOwnerOrFriend(servant.key, ofInterior: cell))
        #expect(!coordinator.isOwnerOrFriend(member.key, ofInterior: cell))

        world.cellOwners[Self.home] = RecordOwnership(
            owner: FormID(CrimeFixture.Factions.shopkeepers)
        )
        #expect(coordinator.isOwnerOrFriend(member.key, ofInterior: cell))
        #expect(!coordinator.isOwnerOrFriend(servant.key, ofInterior: cell))

        let master = try Self.actor(0x711)
        references.placements[master.key] = PluginPlacement(entry: master, home: Self.home)
        store.set(
            CrimeFixture.state([(CrimeFixture.Factions.shopkeepers, 0)]), for: master.key, in: nil
        )
        #expect(coordinator.isOwnerOrFriend(servant.key, ofInterior: cell), "its owner's faction")
        store.set(ActorFactionState(), for: master.key, in: nil)
        #expect(!coordinator.isOwnerOrFriend(servant.key, ofInterior: cell))
        coordinator.scriptedOwner = { key in
            key == servant.key ? .some(.faction(Self.family, requiredRank: 0)) : nil
        }
        #expect(coordinator.isOwnerOrFriend(servant.key, ofInterior: cell))
    }

    /// The unique person who alone owns the plate is asked directly, off the stealth meter
    /// or not (docs/skyrim/scripting/papyrus-script-state.md#stealth-meter-flag).
    @Test func aUniqueOwnerOffTheMeterSeesATheftOfItsOwnThing() throws {
        let person = try Self.actor(0x711)
        references.entries = [person]
        let coordinator = try makeCoordinator()
        let reporter = try #require(coordinator.reporter)
        var watchers = FixedCrimeWitnesses(watching: .player, by: [person.key])
        watchers.offStealthMeter = [person.key]
        reporter.witnesses = watchers
        let owner = ReferenceOwner.actor(CrimeFixture.key(Self.ownerBase))
        let family = ReferenceOwner.faction(Self.family, requiredRank: 0)
        #expect(reporter.stealthTest(owner: owner).witnesses(of: .player).isEmpty, "not unique")
        world.favourTerms[person.key] = CrimeFavourTerms(
            witnessIsUnique: true, rank: 0, speech: 0, targetFavourCost: 0
        )
        #expect(reporter.stealthTest(owner: owner).witnesses(of: .player) == [person.key])
        #expect(reporter.stealthTest(owner: family).witnesses(of: .player).isEmpty)
        #expect(reporter.stealthTest(owner: nil).witnesses(of: .player).isEmpty)
    }

    private static func actor(
        _ objectID: UInt32, base: UInt32 = Self.ownerBase, owner: UInt32? = nil
    ) throws -> RuntimeReferenceEntry {
        var name = Data()
        name.appendUInt32(base)
        var fields = ESMFixture.field("NAME", name) + ESMFixture.field("DATA", Data(count: 24))
        if let owner {
            var link = Data()
            link.appendUInt32(owner)
            fields += ESMFixture.field("XOWN", link)
        }
        let actor = try PlacedActor(record: ESMFixture.parseRecord(ESMFixture.record(
            "ACHR", formID: objectID, data: fields
        )))
        return RuntimeReferenceEntry(
            key: CrimeFixture.key(objectID), formID: FormID(objectID), isPersistent: true,
            record: .actor(actor)
        )
    }

    @Test func aPublicOrAnOwnedCellIsOpenToNoDarkness() throws {
        let owner = try Self.actor(0x711)
        references.entries = [owner]
        let coordinator = try makeCoordinator()
        #expect(!coordinator.isPublicOrOwned(cellOf: owner.key))
        world.trespassFlags[Self.home] = CellTrespassFlags(isPublicArea: true)
        #expect(coordinator.isPublicOrOwned(cellOf: owner.key))
        world.trespassFlags = [:]
        world.cellOwners[Self.home] = RecordOwnership(owner: FormID(Self.ownerBase))
        #expect(coordinator.isPublicOrOwned(cellOf: owner.key))
    }
}
