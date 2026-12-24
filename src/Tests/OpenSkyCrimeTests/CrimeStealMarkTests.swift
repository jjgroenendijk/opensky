// Which container rows show their name in red: the owner, and what a friend allows.

import Foundation
@testable import OpenSkyCrime
import OpenSkyCrimeFixtures
import OpenSkyCrimeInterface
import OpenSkyFactionsInterface
import OpenSkyFeaturesTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import Testing

@MainActor
struct CrimeStealMarkTests {
    private static let home = CellSceneLocation.interior(FormID(0x900))
    private static let chest = ReferenceKey.generated(41)
    private static let ownerBase: UInt32 = 0x710
    private static let shopkeepers = FormID(CrimeFixture.Factions.shopkeepers)

    private let world = FakeCrimeSessionWorld()
    private let references = FakeCrimeReferences(cell: Self.home)

    private func makeCoordinator(rank: UInt16? = nil) throws -> CrimeCoordinator {
        world.references = references
        let records = rank.map { rank in
            RelationshipFixture.record(
                formID: 0xA50, editorID: nil, body: RelationshipFixture.data(
                    parent: 0x7, child: Self.ownerBase, rank: rank
                )
            )
        }
        let friends = try RelationshipStore(plugins: [(
            CrimeFixture.pluginName,
            RelationshipFixture.plugin(relationships: records.map { [$0] } ?? [])
        )])
        return try CrimeCoordinator(
            world: world,
            data: CrimeSessionData(
                runtime: CrimeFixture.runtime(), locations: nil,
                pluginName: CrimeFixture.pluginName, relationships: friends
            ),
            witnesses: nil, storyEvents: nil
        )
    }

    private static func actor(_ objectID: UInt32) throws -> RuntimeReferenceEntry {
        let actor = try PlacedActor(record: ESMFixture.parseRecord(ESMFixture.record(
            "ACHR", formID: objectID,
            data: ESMFixture.field("NAME", ESMFixture.words([ownerBase]))
                + ESMFixture.field("DATA", Data(count: 24))
        )))
        return RuntimeReferenceEntry(
            key: CrimeFixture.key(objectID), formID: FormID(objectID), isPersistent: true,
            record: .actor(actor)
        )
    }

    /// A chest that nobody owns marks no row, even a copy with an owner of its own.
    @Test func anOwnedChestMarksItsRows() throws {
        let coordinator = try makeCoordinator()
        let mark = ItemOwner(form: Self.shopkeepers, rank: nil)
        #expect(!coordinator.marksTheft(of: mark, value: 10, in: Self.chest))
        world.cellOwners[Self.home] = RecordOwnership(owner: Self.shopkeepers, requiredRank: 2)
        #expect(coordinator.marksTheft(of: nil, value: 10, in: Self.chest))
        #expect(!coordinator.marksTheft(
            of: ItemOwner(form: FormID(0x7), rank: nil), value: 10, in: Self.chest
        ))
        world.memberships[.player] = CrimeFixture.state([(CrimeFixture.Factions.shopkeepers, 0)])
        #expect(
            !coordinator.marksTheft(of: nil, value: 10, in: Self.chest),
            "any rank of the player is enough"
        )
    }

    /// A living actor owns what it carries. A friend, rank 1, gives away up to 25 gold.
    @Test func aFriendAllowsACheapCopy() throws {
        let entry = try Self.actor(0x711)
        references.entries = [entry]
        #expect(try makeCoordinator().marksTheft(of: nil, value: 1, in: entry.key))
        let friend = try makeCoordinator(rank: 3)
        #expect(!friend.marksTheft(of: nil, value: 25, in: entry.key))
        #expect(friend.marksTheft(of: nil, value: 26, in: entry.key))
    }
}
