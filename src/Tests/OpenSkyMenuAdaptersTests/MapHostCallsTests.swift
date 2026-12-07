// The map adapter reads the player's cell and stores its marker and fog state through
// the host's ports, and the skills menu writes its UI scene to the session.

import Foundation
import OpenSkyFormatsESM
import OpenSkyMenuAdapters
import OpenSkyRenderCore
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import Testing

@MainActor
struct MapHostCallsTests {
    private let host = MenuHost()
    private static let marker = ReferenceKey.plugin(name: "base.esm", objectID: 0x30)

    @Test func theMapStoresItsStateInTheWorldState() {
        let map = MapWorldAdapter(game: host)
        #expect(map.playerCell == nil)
        map.storeMarkerState(
            MapMarkerState(isVisible: true, isDiscovered: true, canTravelTo: false),
            for: Self.marker
        )
        _ = map.localMapFog
        map.localMapFog = LocalMapFogState()
        #expect(host.fakeWorldState.setCalls.map(\.key) == [Self.marker, .player])
    }

    @Test func aDiscoveryShowsItsNoticeAndPlaysItsMusic() {
        let director = FakeWorldMusicDirectorPort()
        host.fakeAudio.musicDirector = director
        let map = MapWorldAdapter(game: host)
        map.showWorldNotice(.mapMarkerAdded)
        map.playDiscoveryMusic(markerType: 3)
        #expect(host.fakeMessages.postWorldNoticeCalls == [.mapMarkerAdded])
        #expect(director.playDiscoveryMusicCalls == [3])
    }

    @Test func theSkillsMenuWritesItsSceneToTheSession() {
        let session = FakeGameSessionPort()
        host.gameSession = session
        let menus = MenuWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
        menus.skillsRace.uiScene = .empty
        #expect(session.uiSceneValue != nil)
    }
}
