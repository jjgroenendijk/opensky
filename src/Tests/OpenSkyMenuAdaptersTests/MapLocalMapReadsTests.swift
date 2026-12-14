// The map adapter hands the local map look to the session and reads north from the
// NorthMarker.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkySessionTesting
import OpenSkyWorldState
import Testing

@MainActor
struct MapLocalMapReadsTests {
    private let host = MenuHost()

    @Test func theLocalMapLookAndNorthGoThroughTheSession() {
        let session = FakeGameSessionPort()
        host.gameSession = session
        let map = MapWorldAdapter(game: host)
        map.setLocalMapLook(LocalMapLook(fog: nil))
        #expect(session.localMapLook != nil)
        #expect(map.localMapNorth == 0, "outdoors in a world without fixed dimensions")
        let interior = FakeCellScenePort()
        interior.references = .empty
        host.fakeStreamer.interiorScene = interior
        #expect(map.localMapNorth == 0, "an interior without a NorthMarker")
    }
}
