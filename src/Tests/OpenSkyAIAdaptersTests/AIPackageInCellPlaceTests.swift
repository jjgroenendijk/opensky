// An "in cell" package place: the cell's marker point, and a route into an interior cell
// the walker is not in. Synthetic records only.

import Foundation
@testable import OpenSkyAIAdapters
import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct AIPackageInCellPlaceTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private static let actor = ReferenceKey.plugin(name: "Test.esm", objectID: 0x20)
    private static let house: UInt32 = 0x1234
    private static let marker = SIMD3<Float>(5, 6, 7)

    init() throws {
        host.fakeStreamer.residents.residentReferenceIndexResult = .empty
        adapter = AIWorldAdapter(game: host, stage: nil)
        let file = try ESMFile(data: Self.plugin())
        let plugins: [(name: String, file: ESMFile)] = [("Test.esm", file)]
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: plugins)
        )
        let index = RecordIndex(plugins: plugins, recordTypes: ["CELL"])
        let records = FakeAIRecords()
        records.locationStore = LocationStore(
            index: index,
            persistentPlacements: PersistentActorIndex.placements(plugins: plugins, index: index)
        )
        host.aiRecords = records
    }

    /// An interior cell whose persistent references are a static and an `XMarkerHeading`.
    private static func plugin() throws -> Data {
        let fixtures = try CellSceneFixture()
        let refs = fixtures.refrRecord(formID: 0x1300, base: 0x100, position: [90, 90, 90])
            + fixtures.refrRecord(formID: 0x1301, base: 0x34, position: marker)
        var flags = Data()
        flags.appendUInt16(Cell.Flags.interior.rawValue)
        let cell = ESMFixture.record(
            "CELL", formID: house,
            data: ESMFixture.field("EDID", ESMFixture.zstring("House"))
                + ESMFixture.field("DATA", flags)
        )
        let persistent = ESMFixture.childGroup(parent: house, groupType: 8, contents: refs)
        let children = ESMFixture.childGroup(parent: house, groupType: 6, contents: persistent)
        var subLabel = Data()
        subLabel.appendUInt32(3)
        var blockLabel = Data()
        blockLabel.appendUInt32(4)
        let sub = ESMFixture.group(label: subLabel, groupType: 3, contents: cell + children)
        return ESMFixture.tes4(masters: [])
            + ESMFixture.topGroup(
                "CELL", contents: ESMFixture.group(label: blockLabel, groupType: 2, contents: sub)
            )
    }

    private func place() -> SIMD3<Float>? {
        packagePlace(in: Self.house)?.point
    }

    private func packagePlace(in cell: UInt32) -> PackagePlace? {
        adapter.packageMoves.places.packagePlace(
            of: Package.Location(rawKind: 1, value: cell, radius: 0), actor: Self.actor,
            aliasQuest: nil
        )
    }

    /// Two interiors share coordinates, so the place names its cell.
    @Test func thePlaceIsInTheSpaceOfItsCell() {
        host.fakeStreamer.cellLocationResult = .exterior(CellCoordinate(x: 0, y: 0))
        #expect(packagePlace(in: Self.house)?.space == .interior(FormID(Self.house)))
    }

    @Test func aWalkerOutsideTheCellHeadsForItsMarkerThroughTheDoors() {
        host.fakeStreamer.cellLocationResult = .exterior(CellCoordinate(x: 0, y: 0))
        #expect(place() == Self.marker)
        let target = adapter.packageMoves.cellPoints.targets[Self.actor]
        #expect(target?.point == Self.marker)
        #expect(target?.space == .interior(FormID(Self.house)))
    }

    @Test func aWalkerInsideTheCellNeedsNoRouteIn() {
        host.fakeStreamer.cellLocationResult = .interior(FormID(Self.house))
        #expect(place() == Self.marker)
        #expect(place() == Self.marker, "the second ask reads the cache")
        #expect(adapter.packageMoves.cellPoints.targets[Self.actor] == nil)
    }

    @Test func anActorOutsideTheLoadedWorldIsPlacedOnTheMarker() {
        let start = OffscreenPlace(
            location: .exterior(CellCoordinate(x: 0, y: 0)), worldspace: nil, point: .zero,
            radius: 0
        )
        let actor = OffscreenActor(key: Self.actor, base: FormID(0x50), place: start)
        let location = Package.Location(rawKind: 1, value: Self.house, radius: 0)
        let place = adapter.worlds.offscreenPlace(of: location, actor: actor)
        #expect(place?.location == .interior(FormID(Self.house)))
        #expect(place?.point == Self.marker)
        #expect(adapter.worlds.offscreenPlace(of: location, actor: actor) == place)
    }
}
