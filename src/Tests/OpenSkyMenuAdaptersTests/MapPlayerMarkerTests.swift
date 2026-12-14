// The world map's player marker: the worldspace outside, the last place outside kept in
// the world state, and a child worldspace's place on its parent's map.

@testable import OpenSkyFormatsESM
@testable import OpenSkyMenuAdapters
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

    /// Position ÷ scale + offset; a scale of 0 counts as 1.
    @Test func aChildPlaceMovesOntoItsParentsMap() {
        let position = SIMD3<Float>(100, 200, 0)
        let halved = WorldspaceMapOffset(scale: 2, offset: SIMD3(10, 20, 30))
        let broken = WorldspaceMapOffset(scale: 0, offset: SIMD3(10, 20, 30))
        #expect(MapWorldAdapter.HostCalls.parentPosition(of: position, offset: halved) == SIMD3(
            60,
            120,
            30
        ))
        #expect(MapWorldAdapter.HostCalls.parentPosition(of: position, offset: broken) == SIMD3(
            110,
            220,
            30
        ))
    }
}
