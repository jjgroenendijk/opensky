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
