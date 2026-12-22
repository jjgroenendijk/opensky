// The game's order of owners: the encounter zone answers before the cell, and the
// player needs only membership in an owning faction.

import Foundation
@testable import OpenSkyCrime
import OpenSkyCrimeFixtures
@testable import OpenSkyCrimeInterface
@testable import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import Testing

@MainActor
struct OwnershipOrderTests {
    private static let hold = CrimeFixture.key(CrimeFixture.Factions.hold)
    private static let shop = CellSceneLocation.interior(FormID(0x900))
    private static let zone = FormID(0x880)
    private static let plate = ReferenceKey.generated(41)

    /// An `ECZN` owned by the hold faction, rank -1.
    private static func zones() throws -> EncounterZoneStore {
        var data = Data()
        data.appendUInt32(CrimeFixture.Factions.hold)
        data.appendUInt32(0)
        data.append(contentsOf: [0xFF, 1, 0, 0])
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record("ECZN", formID: zone.rawValue, data: ESMFixture.field("DATA", data))
        ])
        return EncounterZoneStore(plugins: [(CrimeFixture.pluginName, file)])
    }

    private static func coordinator(_ world: FakeCrimeSessionWorld) throws -> CrimeCoordinator {
        let data = try CrimeSessionData(
            runtime: CrimeFixture.runtime(),
            locations: CrimeFixture.locationStore(),
            pluginName: CrimeFixture.pluginName,
            encounterZones: zones()
        )
        world.references = FakeCrimeReferences(cell: shop)
        return CrimeCoordinator(world: world, data: data, witnesses: nil, storyEvents: nil)
    }

    @Test func anUnownedItemInAnOwnedZoneIsTheftToTake() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        #expect(coordinator.crimeOwner(of: Self.plate) == nil)

        world.zoneLinks[Self.plate] = Self.zone
        #expect(coordinator.crimeOwner(of: Self.plate)?.key == Self.hold)
        #expect(coordinator.ownershipVerdict(on: Self.plate).isTheft)
    }

    @Test func theZoneAnswersBeforeTheCell() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        world.cellOwners[Self.shop] = RecordOwnership(
            owner: FormID(CrimeFixture.Factions.shopkeepers)
        )
        world.zoneLinks[Self.plate] = Self.zone
        #expect(coordinator.crimeOwner(of: Self.plate)?.key == Self.hold)
    }

    /// A house door with no owner is nobody's, so picking its lock is no crime.
    @Test func aDoorTakesNoOwnerFromItsZoneOrCell() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        world.zoneLinks[Self.plate] = Self.zone
        world.cellOwners[Self.shop] = RecordOwnership(owner: FormID(CrimeFixture.Factions.hold))
        world.ownOwnerOnly = [Self.plate]
        #expect(coordinator.crimeOwner(of: Self.plate) == nil)
        #expect(coordinator.reportLockpicking(of: Self.plate) == 0)
    }

    /// A teleport door with no owner of its own takes the owner of the door it leads to.
    @Test func aDoorTakesTheOwnerOfItsFarDoor() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        let references = FakeCrimeReferences(cell: Self.shop)
        world.references = references
        var link = Data()
        link.appendUInt32(0x951)
        link.append(Data(count: 28))
        var owner = Data()
        owner.appendUInt32(CrimeFixture.Factions.hold)
        references.entries = try [
            Self.door(0x950, fields: ESMFixture.field("XTEL", link)),
            Self.door(0x951, fields: ESMFixture.field("XOWN", owner))
        ]
        #expect(coordinator.crimeOwner(of: references.entries[0].key)?.key == Self.hold)
    }

    /// A body in an owned inn is no one's: looting it is not theft.
    @Test func anActorInAnOwnedCellHasNoOwner() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        let references = FakeCrimeReferences(cell: Self.shop)
        world.references = references
        world.cellOwners[Self.shop] = RecordOwnership(owner: FormID(CrimeFixture.Factions.hold))
        var name = Data()
        name.appendUInt32(0x701)
        let actor = try PlacedActor(record: ESMFixture.parseRecord(ESMFixture.record(
            "ACHR", formID: 0x960,
            data: ESMFixture.field("NAME", name) + ESMFixture.field("DATA", Data(count: 24))
        )))
        references.entries = [RuntimeReferenceEntry(
            key: .plugin(name: CrimeFixture.pluginName, objectID: 0x960),
            formID: FormID(0x960), isPersistent: true, record: .actor(actor)
        )]
        #expect(coordinator.crimeOwner(of: references.entries[0].key) == nil)
        #expect(!coordinator.ownershipVerdict(on: references.entries[0].key).isTheft)
        #expect(coordinator.crimeOwner(of: Self.plate)?.key == Self.hold)
    }

    /// The owner that stays on an item: the reference's own, loaded or not, never the cell's.
    @Test func aReferenceKeepsItsOwnOwnerOnly() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        let references = FakeCrimeReferences(cell: Self.shop)
        world.references = references
        world.cellOwners[Self.shop] = RecordOwnership(owner: FormID(CrimeFixture.Factions.hold))
        let faction = CrimeFixture.Factions.shopkeepers
        var owner = Data()
        owner.appendUInt32(faction)
        var rank = Data()
        rank.appendUInt32(2)
        let owned = try Self.door(
            0x952, fields: ESMFixture.field("XOWN", owner) + ESMFixture.field("XRNK", rank)
        )
        let far = try Self.door(0x953, fields: ESMFixture.field("XOWN", owner))
        let plain = try Self.door(0x954, fields: Data())
        references.entries = [owned, plain]
        references.placements[far.key] = PluginPlacement(entry: far, home: Self.shop)
        let reporter = try #require(coordinator.reporter)

        #expect(reporter.ownOwner(of: owned.key) == ItemOwner(form: FormID(faction), rank: 2))
        #expect(reporter.ownOwner(of: far.key) == ItemOwner(form: FormID(faction), rank: nil))
        #expect(reporter.ownOwner(of: plain.key) == nil)

        coordinator.scriptedOwner = { key in
            key == plain.key ? .some(.faction(Self.hold, requiredRank: 0)) : .some(nil)
        }
        #expect(reporter.ownOwner(of: owned.key) == nil)
        #expect(reporter.ownOwner(of: plain.key)?.form == FormID(CrimeFixture.Factions.hold))
    }

    @Test func aCopyIsJudgedByTheOwnerItNames() throws {
        let world = FakeCrimeSessionWorld()
        let coordinator = try Self.coordinator(world)
        let reporter = try #require(coordinator.reporter)
        let owner = ItemOwner(form: FormID(CrimeFixture.Factions.hold), rank: nil)
        let verdict = reporter.copyVerdict(ownedBy: owner, value: 0, by: .player)
        #expect(verdict.isTheft)
        #expect(verdict.owner?.key == Self.hold)
        let mark = verdict.owner.flatMap(reporter.ownerMark(for:))
        #expect(mark?.form == owner.form)
        let own = ItemOwner(form: FormID(7), rank: nil)
        #expect(!reporter.copyVerdict(ownedBy: own, value: 50, by: .player).isTheft)
        #expect(!reporter.isTrespassing(.player))
    }

    private static func door(_ objectID: UInt32, fields: Data) throws -> RuntimeReferenceEntry {
        var base = Data()
        base.appendUInt32(0x700)
        let reference = try PlacedReference(record: ESMFixture.parseRecord(ESMFixture.record(
            "REFR",
            formID: objectID,
            data: ESMFixture.field("NAME", base) + ESMFixture.field("DATA", Data(count: 24))
                + fields
        )))
        return RuntimeReferenceEntry(
            key: .plugin(name: CrimeFixture.pluginName, objectID: objectID),
            formID: FormID(objectID),
            isPersistent: false,
            record: .reference(reference)
        )
    }

    @Test func thePlayerNeedsOnlyMembershipInAnOwningFaction() {
        let owner = ReferenceOwner.faction(Self.hold, requiredRank: 3)
        let memberships = CrimeFixture.state([(CrimeFixture.Factions.hold, 0)])
        var player = CrimeActor(memberships: memberships)
        #expect(!player.mayUse(owner))
        player.ignoresRequiredRank = true
        #expect(player.mayUse(owner))
        #expect(!CrimeActor(ignoresRank: true).mayUse(owner))
    }
}

extension CrimeActor {
    fileprivate init(ignoresRank: Bool) {
        self.init()
        ignoresRequiredRank = ignoresRank
    }
}
