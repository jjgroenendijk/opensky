// The bases and locations of persistent references that no loaded cell holds, and the
// first roll of an item an alias creates.

import Foundation
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFeaturesTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkySessionTesting
@testable import OpenSkyStoryAdapters
import OpenSkyWorldState
import Testing

@MainActor
struct StoryOutsideMemoryTests {
    private static let hold = id(0x500)
    private static let village = id(0x501)

    private static func id(_ objectID: UInt32) -> ResolvedFormID {
        ResolvedFormID(plugin: "test.esm", objectID: objectID)
    }

    private static func key(_ objectID: UInt32) -> ReferenceKey {
        ReferenceKey(resolved: id(objectID))
    }

    private static func placement(
        _ objectID: UInt32, x: Float, location: ResolvedFormID?, worldspace: ResolvedFormID?
    ) throws -> PersistentPlacement {
        let place = PlacedReference.Placement(position: SIMD3(x, 0, 0), rotation: .zero)
        return PersistentPlacement(
            key: key(objectID), formID: FormID(objectID),
            record: .actor(PlacedActor(
                spawnedBase: FormID(0x40), placement: place, scale: 1, formID: FormID(objectID)
            )),
            actorBase: key(0x40), location: location, worldspace: worldspace
        )
    }

    /// The village owns cell (0, 0) of the worldspace, and the hold lists one unique actor.
    private static func store(_ placements: [PersistentPlacement]) throws -> LocationStore {
        let locations = LocationFixture.recordBytes(0x501, "Village", cellLists: [
            .init("LCEC", worldspace: 0x3C, cells: [CellCoordinate(x: 0, y: 0)])
        ]) + ESMFixture.record(
            "LCTN", formID: 0x500, data: ESMFixture.field("EDID", ESMFixture.zstring("Hold"))
                + ESMFixture.field("LCUN", ESMFixture.words([0x50, 0x200, 0x500]))
        )
        let file = try ESMFile(
            data: ESMFixture.tes4() + ESMFixture.topGroup("LCTN", contents: locations)
        )
        return LocationStore(
            index: RecordIndex(plugins: [("test.esm", file)], recordTypes: ["LCTN"]),
            persistentPlacements: placements
        )
    }

    @Test func aPersistentReferenceIsInTheLocationOfItsPlace() throws {
        let world = Self.id(0x3C)
        let memory = try OutsideMemory(locations: Self.store([
            Self.placement(0x20, x: 100, location: Self.hold, worldspace: world),
            Self.placement(0x21, x: 9000, location: Self.hold, worldspace: world),
            Self.placement(0x22, x: 100, location: Self.hold, worldspace: nil)
        ]))
        let store = WorldStateStore()
        #expect(memory.location(of: Self.key(0x20), in: store) == Self.village)
        #expect(memory.location(of: Self.key(0x21), in: store) == Self.hold)
        #expect(memory.location(of: Self.key(0x22), in: store) == Self.hold)
        #expect(memory.location(of: Self.key(0x99), in: store) == nil)
    }

    /// The saved move decides, not the place the plugin gives.
    @Test func aMovedReferenceIsInTheLocationOfItsPresentPlace() throws {
        let memory = try OutsideMemory(locations: Self.store([
            Self.placement(0x21, x: 9000, location: Self.hold, worldspace: Self.id(0x3C))
        ]))
        let store = WorldStateStore()
        store.set(ReferenceTransformOverride(
            placement: PlacedReference.Placement(position: SIMD3(100, 0, 0), rotation: .zero),
            scale: 1
        ), for: Self.key(0x21))
        #expect(memory.location(of: Self.key(0x21), in: store) == Self.village)
        store.set(
            ReferenceRelocation(location: .interior(FormID(0x77))), for: Self.key(0x21)
        )
        #expect(memory.location(of: Self.key(0x21), in: store) == Self.hold)
        store.set(
            ReferenceRelocation(
                location: .exterior(CellCoordinate(x: 0, y: 0)), worldspace: "Unknown"
            ),
            for: Self.key(0x21)
        )
        #expect(memory.location(of: Self.key(0x21), in: store) == Self.hold)
    }

    /// The zone of the worldspace comes after the cell and the worldspace's own location.
    @Test func aWorldspaceGivesTheLocationOfItsEncounterZone() throws {
        let zone = ESMFixture.record(
            "ECZN", formID: 0x900, data: ESMFixture.field(
                "DATA", ESMFixture.words([0, 0x501]) + Data([0xFF, 30, 0, 0])
            )
        )
        let world = ESMFixture.record(
            "WRLD", formID: 0x3C, data: ESMFixture.field("EDID", ESMFixture.zstring("Wild"))
                + ESMFixture.field("XEZN", ESMFixture.words([0x900]))
        )
        let marked = ESMFixture.record(
            "LCTN", formID: 0x501, data: ESMFixture.field("EDID", ESMFixture.zstring("Camp"))
                + ESMFixture.field("MNAM", ESMFixture.words([0x21]))
        )
        let file = try ESMFile(
            data: ESMFixture.tes4() + ESMFixture.topGroup("LCTN", contents: marked)
                + ESMFixture.topGroup("ECZN", contents: zone)
                + ESMFixture.topGroup("WRLD", contents: world)
        )
        let memory = try OutsideMemory(locations: LocationStore(
            index: RecordIndex(
                plugins: [("test.esm", file)], recordTypes: ["LCTN", "ECZN", "WRLD"]
            ),
            persistentPlacements: [
                Self.placement(0x21, x: 9000, location: Self.hold, worldspace: Self.id(0x3C))
            ]
        ))
        let store = WorldStateStore()
        #expect(memory.location(of: Self.key(0x21), in: store) == Self.village)
        #expect(memory.markerPosition(of: Self.village, in: store) == SIMD3(9000, 0, 0))
        #expect(memory.markerPosition(of: Self.hold, in: store) == nil)
    }

    @Test func aListedUniqueActorHasABaseAndAStandIn() throws {
        let memory = try OutsideMemory(locations: Self.store([
            Self.placement(0x20, x: 0, location: nil, worldspace: nil)
        ]))
        #expect(memory.actorBases[Self.key(0x20)] == Self.key(0x40))
        #expect(memory.actorBases[Self.key(0x200)] == Self.key(0x50))
        #expect(memory.listedActors[Self.key(0x200)]?.placedActor?.base == FormID(0x50))
        #expect(memory.listedActorLocations[Self.key(0x200)] == Self.hold)
        #expect(memory.listedActors[Self.key(0x20)] == nil)
    }

    @Test func aCreatedLeveledItemIsTheFirstRollAtThePlayersLevel() throws {
        let host = StoryHost()
        let adapter = StoryWorldAdapter(game: host, stage: nil, now: { Date() })
        let list = InventoryBaselineFixture.singlePickList
        #expect(adapter.firstRoll(of: list) == list)
        let inventory = FakeInventoryRuntimePort()
        inventory.baselinesValue = try InventoryBaselineFixture.resolver()
        inventory.rollResult = LeveledListRoller(playerLevel: PlayerLevelSource(5))
            .roll(forActor: FormID(0x7))
        let runtime = FakeWorldItemRuntimePort()
        runtime.inventory = inventory
        runtime.player = .player
        host.fakeInventory.runtime = runtime
        #expect(adapter.firstRoll(of: list) == InventoryBaselineFixture.cuirass)
        #expect(adapter.firstRoll(of: InventoryBaselineFixture.sword)
            == InventoryBaselineFixture.sword)
        #expect(adapter.firstRoll(of: InventoryBaselineFixture.emptyList) == nil)
    }
}

extension StoryOutsideMemoryTests {
    /// A search outside the loaded cells knows every persistent and listed actor.
    @Test func aSearchGetsTheReferencesOutsideMemory() throws {
        let locations = try Self.store([
            Self.placement(0x20, x: 100, location: Self.hold, worldspace: Self.id(0x3C))
        ])
        let host = StoryHost()
        host.fakeStreamer.residents.residentReferenceIndexResult = .empty
        host.fakeDialogueWorld.conditionContextResult = ConditionContext()
        let owner = StoryWorldAdapter(
            game: host, stage: nil, now: { Date(timeIntervalSinceReferenceDate: 0) }
        )
        let access = owner.questAccess(
            store: WorldStateStore(), quests: .empty, locations: locations
        )
        let runtime = try #require(access as? QuestRuntime)
        let search = try #require(runtime.referenceSearch?())
        #expect(search.listedActors?[Self.key(0x200)] != nil)
        #expect(search.locationOutside(Self.key(0x20)) == Self.village)
        #expect(search.isUnique(Self.key(0x40)))
        #expect(!search.isDueToRespawn(Self.key(0x20)))
        #expect(!search.isListEntryDueToRespawn(Self.key(0x20)))
        #expect(search.specialReferenceChanges().isEmpty)
    }
}
