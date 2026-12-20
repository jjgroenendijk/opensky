// A quest alias search walks only the worldspace's cell range: the loaded references by
// the resident worldspace, the persistent ones by their own worldspace
// (docs/skyrim/formats/world-records.md#how-the-game-uses-the-worldspace-extras).

import Foundation
import OpenSkyConditions
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyQuestsInterface
@testable import OpenSkyStoryAdapters
import OpenSkyWorldState
import Testing

@MainActor
struct StorySearchedCellsTests {
    private static func key(_ objectID: UInt32) -> ReferenceKey {
        .plugin(name: "test.esm", objectID: objectID)
    }

    private static func reference(_ formID: UInt32, x: Float) throws -> PlacedReference {
        var name = Data()
        name.appendUInt32(0x900)
        var place = Data()
        place.appendUInt32(x.bitPattern)
        place.append(Data(count: 20))
        let fields = ESMFixture.field("NAME", name) + ESMFixture.field("DATA", place)
        return try PlacedReference(
            record: ESMFixture.parseRecord(ESMFixture.record("REFR", formID: formID, data: fields))
        )
    }

    private static func entry(_ formID: UInt32, x: Float) throws -> RuntimeReferenceEntry {
        try RuntimeReferenceEntry(
            key: key(formID), formID: FormID(formID), isPersistent: false,
            record: .reference(reference(formID, x: x))
        )
    }

    /// Cells x 0 and 1 of "TestWorld" are searched; x 8200 lies in cell 2, past the range.
    private static func locations(persistent: [PersistentPlacement]) throws -> LocationStore {
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("TestWorld"))
            + ESMFixture.field("DATA", Data([0]))
            + ESMFixture.field("NAM0", ESMFixture.f32([0, 0]))
            + ESMFixture.field("NAM9", ESMFixture.f32([8192, 8192]))
        let plugin = try ESMFixture.plugin(records: [
            ESMFixture.record("WRLD", formID: 0x3C, data: fields)
        ])
        let index = RecordIndex(plugins: [("Test.esm", plugin)], recordTypes: ["WRLD"])
        return LocationStore(index: index, persistentPlacements: persistent)
    }

    @Test func aSearchSkipsReferencesPastTheWorldspaceCellRange() throws {
        let probe = try Self.locations(persistent: [])
        let world = try #require(probe.worldspaceCellRanges.byWorldspace.keys.first)
        let persistent = try [
            PersistentPlacement(
                key: Self.key(0x30), formID: FormID(0x30),
                record: .reference(Self.reference(0x30, x: 8200)), actorBase: nil,
                worldspace: world
            ),
            PersistentPlacement(
                key: Self.key(0x31), formID: FormID(0x31),
                record: .reference(Self.reference(0x31, x: 100)), actorBase: nil,
                worldspace: nil
            )
        ]
        let locations = try Self.locations(persistent: persistent)
        let worlds = StoryWorldAdapter.persistentWorlds(of: locations)
        #expect(worlds[Self.key(0x30)] == world)
        #expect(worlds[Self.key(0x31)] == nil)

        let loaded = try RuntimeReferenceIndex(entries: [
            Self.entry(0x10, x: 100), Self.entry(0x11, x: 8200)
        ])
        var search = QuestReferenceSearch(
            references: loaded, origin: nil, context: ConditionContext()
        ) { _ in false }
        search.persistent = try RuntimeReferenceIndex(entries: [
            Self.entry(0x30, x: 8200), Self.entry(0x31, x: 100)
        ])
        StoryWorldAdapter.SearchedCells.limit(
            &search, locations: locations, residentWorldspace: "testworld",
            persistentWorlds: worlds
        )
        #expect(search.isInSearchedCells(Self.key(0x10)))
        #expect(!search.isInSearchedCells(Self.key(0x11)))
        #expect(!search.isInSearchedCellsOutside(Self.key(0x30)))
        // An interior reference has no worldspace, so no range limits it.
        #expect(search.isInSearchedCellsOutside(Self.key(0x31)))

        // The list outside the loaded area is built once and kept for the session.
        let outside = SearchedOutside()
        #expect(outside.keys(of: search) == [Self.key(0x31)])
        search.persistent = .empty
        #expect(outside.keys(of: search) == [Self.key(0x31)])
    }
}
