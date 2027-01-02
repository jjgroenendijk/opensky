// A session scope built over synthetic stores builds every coordinator from
// its initializer, with no renderer and no late setter.

@testable import OpenSkyCells
import OpenSkyCrime
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
@testable import OpenSkyPlay
import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkySessionAdapters
import OpenSkyWorldFixtures
import OpenSkyWorldState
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

    /// The cursor and the wheel reach the open menu. With no movie a press is Accept.
    @Test(arguments: [ContainerMenuModel.Mode.container, .barter])
    func theContainerMenusTakeTheMouse(mode: ContainerMenuModel.Mode) {
        let scope = Self.scope()
        let menu = scope.containerMenu
        let mouse = ContainerMenuMouse(owner: menu)
        let press = MenuPointerEvent(.pressed, location: .zero, viewSize: SIMD2(1, 1))
        mouse.route(press)
        mouse.scroll(steps: 1)
        #expect(!menu.isOpen)
        menu.setMode(mode)
        menu.target(
            InventoryHolder(key: .generated(1), owner: .actor(base: FormID(1))), name: "Chest"
        )
        menu.open()
        #expect(scope.menuMode.topMenu.map(MenuRouter.cursorMenus.contains) == true)
        scope.menuRouter.route(MenuPointerEvent(
            .moved, location: .zero, viewSize: SIMD2(1, 1)
        ))
        scope.menuRouter.route(press)
        mouse.scroll(steps: 1)
        #expect(menu.isOpen)
    }

    /// A saved or deleted file reaches both pages of the pause menu; closed, they ignore it.
    @Test func aChangedSaveFileLeavesAClosedMenuClosed() {
        let scope = Self.scope()
        scope.saveGames.onSaveFilesChanged()
        #expect(!scope.systemMenu.isOpen)
        #expect(!scope.journalMenu.isOpen)
    }

    /// The text of an older run reads the objects the run stored.
    @Test func anOlderRunNamesItsOwnAliases() {
        let scope = Self.scope()
        let runtime = QuestRuntime(store: WorldStateStore(), quests: QuestStore(plugins: []))
        var run = QuestJournalRun(quest: .generated(1), number: 1)
        run.objects = [3: FormID(0x42)]
        let namer = JournalAliasNamer(
            game: scope.ports, globals: .empty, olderRun: run
        )
        #expect(namer.storedObject(3, FormID(0x100)) == FormID(0x42))
        #expect(namer.storedObject(4, FormID(0x100)) == nil)
        let naming = scope.journalMenu.aliasNaming(runtime: runtime, olderRun: run)
        #expect(naming.name(ofAlias: 4, in: FormID(0x100)) == nil)
        #expect(naming.global(FormID(0x100), "Missing") == nil)
    }

    @Test func crimeReportsStoryEventsToTheScopesStoryWorld() {
        let scope = Self.scope()
        #expect((scope.crime.storyEvents as AnyObject?) === scope.storyWorld)
    }
}
