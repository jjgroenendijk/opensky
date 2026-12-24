// A session scope built over synthetic stores builds every coordinator from
// its initializer, with no renderer and no late setter.

@testable import OpenSky
@testable import OpenSkyCells
import OpenSkyCrime
import OpenSkyFormatsESM
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyWorldFixtures
import OpenSkyWorldTesting
import Testing

@MainActor
struct GameSessionScopeTests {
    private static func scope() -> GameSessionScope {
        let data = WorldDataStores(
            scriptFormIDResolver: FormIDResolver(pluginName: "Skyrim.esm", masters: [])
        )
        return GameSessionScope(
            worldData: data,
            cellRunner: nil,
            gameSession: nil,
            streamer: CellStreamerFixture.makeStreamer(runner: ManualCellBuildRunner()),
            services: GameAppServices(),
            parts: GameSessionScopeFactories.init(scope:)
        )
    }

    /// The menus read the session's world data, so a quest route knows the lockpick item.
    @Test func theMenuRecordsNameTheLockpick() {
        var data = WorldDataStores(
            scriptFormIDResolver: FormIDResolver(pluginName: "Skyrim.esm", masters: [])
        )
        data.rules.lockTrapData.lockpickItem = FormID(0xA)
        #expect((data as any MenuRecordsPort).lockpickItem == FormID(0xA))
    }

    @Test func everyCoordinatorBuildsFromTheScope() {
        let scope = Self.scope()
        #expect(scope.worldData != nil)
        _ = scope.actorValues
        _ = scope.factions
        _ = scope.perception
        _ = scope.perks
        _ = scope.progression
        _ = scope.combat
        _ = scope.ragdoll
        _ = scope.packages
        _ = scope.idles
        _ = scope.player
        _ = scope.dialogue
        _ = scope.scenes
        _ = scope.storyManager
        _ = scope.actorGraphs
        _ = scope.objectBehaviors
        _ = scope.sequenceDoors
        _ = scope.mounts
        _ = scope.vehicles
        _ = scope.hazards
        _ = scope.runtimeState
        _ = scope.benchmarkTour
        _ = scope.systemMenu
        _ = scope.raceMenu
        _ = scope.menuScreens
    }

    @Test func aClosedItemMenuIgnoresTheZoomAndTheStick() {
        let scope = Self.scope()
        scope.containerMenu.switchZoom()
        scope.menuScreens.switchItemZoom()
        scope.containerMenu.lookStick(SIMD2(1, 0))
        scope.menuScreens.lookStick(SIMD2(1, 0))
        scope.containerMenu.tick(now: 1)
        scope.menuScreens.scroll(steps: 1)
        #expect(scope.containerMenu.snapshot.preview == nil)
        #expect(scope.menuScreens.itemPreview == nil)
        #expect(!scope.containerMenu.itemPreview.isZooming)
    }

    @Test func crimeReportsStoryEventsToTheScopesStoryWorld() {
        let scope = Self.scope()
        #expect((scope.crime.storyEvents as AnyObject?) === scope.storyWorld)
    }
}
