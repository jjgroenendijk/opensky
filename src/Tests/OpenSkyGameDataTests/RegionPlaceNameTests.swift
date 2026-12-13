// The place name from the regions' map names, the cell's name, and the world's name.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import Testing

struct RegionPlaceNameTests {
    private static let worldspace: UInt32 = 0x3C

    @Test func anOverrideBeatsPriorityAndTheCellNameComesNext() {
        let low = RegionPlaceName.Candidate(name: "Skyrim", priority: 70)
        let high = RegionPlaceName.Candidate(name: "Whiterun", priority: 60, isOverride: true)
        #expect(RegionPlaceName.name(
            of: .loadedCell(regions: [low, high], name: "Cell"), worldName: "World"
        ) == "Whiterun")
        #expect(RegionPlaceName.name(
            of: .loadedCell(
                regions: [low, RegionPlaceName.Candidate(name: "Rift", priority: 71)],
                name: nil
            ),
            worldName: nil
        ) == "Rift")
        #expect(RegionPlaceName.name(of: .loadedCell(regions: [], name: "Cell"), worldName: "W")
            == "Cell")
        #expect(RegionPlaceName.name(of: .loadedCell(regions: [], name: ""), worldName: "World")
            == "World")
        #expect(RegionPlaceName.name(of: .point(regions: []), worldName: nil) == "Wilderness")
    }

    @Test func theMapRegionsHoldingAPointAreFound() throws {
        let plugin = ESMFixture.tes4()
            + ESMFixture.topGroup(
                "REGN",
                contents: Self.region(0x100, mapName: "Whiterun")
                    + Self.region(0x101, mapName: nil)
            )
        let store = try WeatherStore(file: ESMFile(data: plugin))
        let world = FormID(Self.worldspace)
        #expect(store.mapRegions(at: SIMD2(10, 10), worldspace: world) == [FormID(0x100)])
        #expect(store.mapRegions(at: SIMD2(90, 90), worldspace: world).isEmpty)
        #expect(store.mapRegions(at: SIMD2(10, 10), worldspace: FormID(0x99)).isEmpty)
        let candidates = store.mapCandidates([FormID(0x100), FormID(0x101)]) {
            if case let .inline(text) = $0 { return text }
            return nil
        }
        #expect(candidates == [RegionPlaceName.Candidate(name: "Whiterun", priority: 50)])
        #expect(RegionPlaceName.name(of: .point(regions: candidates), worldName: nil)
            == "Whiterun")
    }

    private static func region(_ formID: UInt32, mapName: String?) -> Data {
        var wnam = Data()
        wnam.appendUInt32(worldspace)
        var rpli = Data()
        rpli.appendUInt32(0)
        var rpld = Data()
        for (x, y) in [(0, 0), (100, 0), (0, 100)] as [(Float, Float)] {
            rpld.appendFloat32(x)
            rpld.appendFloat32(y)
        }
        var fields = ESMFixture.field("EDID", ESMFixture.zstring("Region\(formID)"))
            + ESMFixture.field("WNAM", wnam)
            + ESMFixture.field("RPLI", rpli)
            + ESMFixture.field("RPLD", rpld)
            + ESMFixture.field("RDAT", Data([4, 0, 0, 0, 0, 50, 0, 0]))
        if let mapName {
            fields += ESMFixture.field("RDMP", ESMFixture.zstring(mapName))
        }
        return ESMFixture.record("REGN", formID: formID, flags: 0, data: fields)
    }
}
