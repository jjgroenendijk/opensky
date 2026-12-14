// The map adapter hands the local map look to the session.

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

    @Test func theLocalMapLookGoesThroughTheSession() {
        let session = FakeGameSessionPort()
        host.gameSession = session
        let map = MapWorldAdapter(game: host)
        map.setLocalMapLook(LocalMapLook(fog: nil))
        #expect(session.localMapLook != nil)
    }
}
