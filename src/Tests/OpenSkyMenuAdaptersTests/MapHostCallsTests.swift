// The map adapter reads the player's cell and stores its marker and fog state through
// the host's ports, and the skills menu writes its UI scene to the session.

import Foundation
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyMenuAdapters
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyScriptingInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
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

    @Test func theMapReadsTheFieldOfViewOfTheSession() {
        let map = MapWorldAdapter(game: host)
        #expect(map.mapFieldOfView == 1)
        let session = FakeGameSessionPort()
        session.sessionFOVYRadians = 0.5
        host.gameSession = session
        #expect(map.mapFieldOfView == 0.5)
    }

    /// The other actors get the real seconds of the walk, and the clock its game time.
    @Test func aFastTravelPassesItsTimeToTheActors() throws {
        let session = FakeGameSessionPort()
        session.gameClockValue = GameClock()
        session.gameTimeValue = RendererGameTime()
        session.currentTimescale = 20
        session.freeFlyCameraValue = FreeFlyCamera(position: .zero, yaw: 0, pitch: 0)
        host.gameSession = session
        host.renderer = FakeRendererPort()
        let map = MapWorldAdapter(game: host)
        let site = MapMarkerSite(
            key: Self.marker, name: "Tower", position: SIMD3(100_000, 0, 0),
            state: MapMarkerState(isVisible: true, isDiscovered: true, canTravelTo: true)
        )
        #expect(map.travel(to: site, isFromMap: true))
        let walked = session.gameTime.clock.totalGameSeconds
        let trips = host.fakeMountWorld.takeMountsAlongCalls
        #expect(trips.map(\.position) == [site.position])
        #expect(trips.map(\.isFromMap) == [true])
        host.fakeMountWorld.flyingMounts = [Self.marker]
        #expect(map.travel(to: site, isFromMap: false))
        #expect(host.fakeMountWorld.takeMountsAlongCalls.last?.isFromMap == false)
        let start = GameClock().totalGameSeconds
        #expect(session.gameTime.clock.totalGameSeconds - walked < walked - start)
        host.fakeMountWorld.flyingMounts = []
        #expect(host.fakeFurniture.standCalls.map(\.exit) == [.instant, .instant])
        #expect(host.fakePackages.passTravelCalls.count == 2)
        #expect(try #require(host.fakePackages.passTravelCalls.first) > 0)
        #expect(session.gameTime.clock.totalGameSeconds > GameClock().totalGameSeconds)
        #expect(host.fakeSaveGames.autosaveCalls == [.travel, .travel])
    }

    @Test func theContextTellsADragonFromAHorse() {
        host.fakeCombat.combatLoopSnapshotValue = .unavailable
        let map = MapWorldAdapter(game: host)
        let site = MapMarkerSite(
            key: Self.marker,
            name: "Tower",
            position: SIMD3(100, 200, 300),
            state: MapMarkerState(isVisible: true, isDiscovered: true, canTravelTo: true)
        )
        #expect(!map.fastTravelContext.ridingDragon)
        host.fakeMountWorld.flyingMounts = [Self.marker]
        #expect(map.fastTravelContext.ridingDragon)
        // The travel needs a session, and a travel that did not run moves no mount.
        #expect(map.fastTravelContext.dragonCannotFly, "it stands")
        host.fakeMountWorld.canDragonTravel = true
        #expect(!map.fastTravelContext.dragonCannotFly && !map.fastTravelContext.ridingHorse)
        #expect(!map.travel(to: site, isFromMap: true))
        #expect(host.fakeMountWorld.takeMountsAlongCalls.isEmpty)
        host.fakeMountWorld.flyingMounts = []
        host.fakeMountWorld.riddenMount = Self.marker
        #expect(map.fastTravelContext.ridingHorse)
    }
}
