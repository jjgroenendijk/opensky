// The name of the place a reference is in: its loaded cell first, then the regions around it.
// docs/skyrim/formats/weather.md#regn.

import Foundation
import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMenuAdapters
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct ReferencePlaceNameTests {
    private static let reference = ReferenceKey.plugin(name: "test.esm", objectID: 0x210)
    private static let world: UInt32 = 0x3C
    private static let cell: UInt32 = 0x50

    private let host = MenuHost()
    private let map: MapWorldAdapter

    /// A world whose region with a map name covers the square from 0 to 100.
    init() throws {
        map = MapWorldAdapter(game: host)
        host.localizedStringsLoader = {
            LocalizedStrings(vfs: InMemoryFileSource(), pluginName: "Test.esm", language: "english")
        }
        let file = try ESMFile(
            data: ESMFixture.tes4(masters: [])
                + ESMFixture.topGroup("REGN", contents: Self.region)
                + ESMFixture.topGroup("WRLD", contents: ESMFixture.record(
                    "WRLD", formID: Self.world, data: Self.names("Tamriel", "Skyrim")
                ))
                + ESMFixture.topGroup("CELL", contents: ESMFixture.record(
                    "CELL", formID: Self.cell,
                    data: Self.names("Inn", "The Inn") + ESMFixture.field("DATA", Data([1, 0]))
                ))
        )
        let weather = FakeWeatherSystemPort()
        weather.store = try WeatherStore(file: file)
        let session = FakeGameSessionPort()
        session.weather = weather
        host.gameSession = session
        host.fakeStreamer.placedRecords = PlacedRecordLookup(
            index: LoadOrderRecordIndex(plugins: [("Test.esm", file)])
        )
    }

    private static func names(_ editorID: String, _ name: String) -> Data {
        ESMFixture.field("EDID", ESMFixture.zstring(editorID))
            + ESMFixture.field("FULL", ESMFixture.zstring(name))
    }

    private static var region: Data {
        var worldspace = Data()
        worldspace.appendUInt32(world)
        var edge = Data()
        edge.appendUInt32(0)
        var outline = Data()
        for (x, y) in [(0, 0), (100, 0), (100, 100), (0, 100)] as [(Float, Float)] {
            outline.appendFloat32(x)
            outline.appendFloat32(y)
        }
        return ESMFixture.record(
            "REGN",
            formID: 0x100,
            data: ESMFixture.field("WNAM", worldspace) + ESMFixture.field("RPLI", edge)
                + ESMFixture.field("RPLD", outline)
                + ESMFixture.field("RDAT", Data([4, 0, 0, 0, 0, 50, 0, 0]))
                + ESMFixture.field("RDMP", ESMFixture.zstring("Whiterun"))
        )
    }

    private func name(at position: SIMD3<Float>, home: CellSceneLocation) throws -> String? {
        let record = try CellSceneFixture().refrRecord(
            formID: 0x210, base: 0x30, position: position
        )
        let entry = try RuntimeReferenceEntry(
            key: Self.reference, formID: FormID(0x210), isPersistent: true,
            record: .reference(PlacedReference(record: ESMFixture.parseRecord(record)))
        )
        return map.sites.placeName(
            notLoaded: PluginPlacement(entry: entry, home: home, worldspace: "Tamriel")
        )
    }

    @Test func aReferenceInALoadedCellTakesTheNameOfTheCell() {
        let square = CellCoordinate(x: 1, y: 2)
        let scene = FakeCellScenePort()
        scene.worldspaceName = .inline("Skyrim")
        host.fakeStreamer.composition.cells = [square: scene]
        host.fakeStreamer.cellLocationResult = .exterior(square)
        #expect(map.placeName(of: Self.reference) == "Skyrim")
        scene.placeName = "Whiterun"
        #expect(map.placeName(of: Self.reference) == "Whiterun")
        let interior = FakeCellScenePort()
        interior.cellName = .inline("The Inn")
        host.fakeStreamer.interiorScene = interior
        host.fakeStreamer.cellLocationResult = .interior(FormID(Self.cell))
        #expect(map.placeName(of: Self.reference) == "The Inn")
    }

    @Test func aReferenceFarAwayTakesTheRegionAroundItOrTheWorld() throws {
        #expect(map.placeName(of: Self.reference) == nil)
        let square = CellSceneLocation.exterior(CellCoordinate(x: 0, y: 0))
        #expect(try name(at: SIMD3(50, 50, 0), home: square) == "Whiterun")
        #expect(try name(at: SIMD3(500, 50, 0), home: square) == "Skyrim")
        #expect(try name(at: .zero, home: .interior(FormID(Self.cell))) == "The Inn")
        #expect(try name(at: .zero, home: .interior(FormID(0x51))) == "Wilderness")
    }
}
