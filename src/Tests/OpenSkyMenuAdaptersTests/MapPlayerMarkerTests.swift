// The world map's player marker: the worldspace outside, the last place outside kept in
// the world state, and a child worldspace's place on its parent's map.

import Foundation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
@testable import OpenSkyMenuAdapters
import OpenSkyMenusInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct MapPlayerMarkerTests {
    private let host = MenuHost()

    @Test func onlyAnExteriorHasAWorldspace() {
        let map = MapWorldAdapter(game: host)
        host.fakeStreamer.worldspaceEditorID = "WhiterunWorld"
        #expect(map.exteriorWorldspace == "WhiterunWorld")
        host.fakeStreamer.isInterior = true
        #expect(map.exteriorWorldspace == nil)
    }

    @Test func theLandUnderTheMapCameraIsTheMapsLODElseLoadedLand() {
        let map = MapWorldAdapter(game: host)
        host.fakeStreamer.worldspaceEditorID = "WhiterunWorld"
        #expect(map.mapLandHeight(at: .zero) == nil, "loaded land of another worldspace")
        host.fakeStreamer.worldMapLandHeightResult = 512
        #expect(map.mapLandHeight(at: SIMD2(1, 2)) == 512)
        #expect(host.fakeStreamer.worldMapLandHeightCalls.last == SIMD2(1, 2))
    }

    @Test func theMapTurnsByThePlayersLookSettings() {
        let map = MapWorldAdapter(game: host)
        host.fakeCameraInput.lookScale = 2
        host.fakeCameraInput.invertLook = true
        #expect(map.mapLook.mouseScale == 2)
        #expect(map.mapLook.stickScale == 2)
        #expect(map.mapLook.invertsY)
    }

    @Test func theLastPlaceOutsideLivesInThePlayersWorldState() {
        let map = MapWorldAdapter(game: host)
        let place = LastExteriorPlace(worldspace: "Tamriel", position: SIMD3(1, 2, 3))
        host.fakeWorldState.componentResult = place
        #expect(map.lastExteriorPlace?.position == SIMD3(1, 2, 3))
        map.lastExteriorPlace = place
        #expect(host.fakeWorldState.setCalls.map(\.key) == [.player])
        map.lastExteriorPlace = nil
        #expect(host.fakeWorldState.resetKindForCalls.map(\.kind) == [.lastExteriorPlace])
    }

    @Test func withoutAMapWorldspaceThereIsNoMarker() {
        let map = MapWorldAdapter(game: host)
        #expect(map.mapPlayerPosition == nil)
        let place = LastExteriorPlace(worldspace: "Tamriel", position: SIMD3(1, 2, 3))
        #expect(map.onMap(place, map: "Tamriel") == SIMD3(1, 2, 3))
    }

    @Test func theCloudModelOfTheMapGoesToTheSession() throws {
        let map = MapWorldAdapter(game: host)
        let session = FakeGameSessionPort()
        host.gameSession = session
        #expect(!map.loadMapClouds(), "no records yet")
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("Tamriel"))
            + ESMFixture.field("DATA", Data([0]))
            + ESMFixture.field("MODL", ESMFixture.zstring("Sky\\Isle.nif"))
        let file = try ESMFixture.plugin(records: [
            ESMFixture.record("WRLD", formID: 0x3C, data: fields)
        ])
        let records = FakeMenuRecords()
        records.menuRecords = MenuRecordData(
            loadOrder: LoadOrderPlugins([("Base.esm", file)]),
            settings: GameSettingStore(plugins: [])
        )
        host.menuRecords = records
        host.fakeStreamer.worldspaceEditorID = "Tamriel"
        #expect(map.loadMapClouds())
        #expect(session.worldMapCloudModel == "Sky\\Isle.nif")
    }

    /// `(p - pivot) × scale + pivot + offset`: Blackreach's 2.5, Sovngarde's mirror, and a
    /// scale of 0 or 1 that adds only the offset.
    @Test func aChildPlaceMovesOntoItsParentsMapAroundThePivot() {
        let position = SIMD3<Float>(100, 200, 50)
        let pivot = SIMD2<Float>(-100, 0)
        let grown = WorldspaceMapOffset(scale: 2.5, offset: SIMD3(10, 20, 30))
        #expect(grown.onParentMap(position, pivot: pivot) == SIMD3(410, 520, 155))
        let mirrored = WorldspaceMapOffset(scale: -1, offset: .zero)
        #expect(mirrored.onParentMap(position, pivot: pivot) == SIMD3(-300, -200, -50))
        for scale: Float in [0, 1] {
            let shifted = WorldspaceMapOffset(scale: scale, offset: SIMD3(10, 20, 30))
            #expect(shifted.onParentMap(position, pivot: pivot) == SIMD3(110, 220, 80))
        }
    }
}
