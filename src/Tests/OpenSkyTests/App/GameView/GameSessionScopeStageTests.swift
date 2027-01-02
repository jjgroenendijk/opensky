// A session scope built over a real stage builds every adapter and coordinator, and
// starts. An adapter that read a coordinator in its initializer would build itself again
// and never return. Needs Metal 4.

import MetalKit
@testable import OpenSkyCells
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMenus
import OpenSkyMenusInterface
@testable import OpenSkyPlay
import OpenSkyTagsTesting
import OpenSkyWorld
import OpenSkyWorldFixtures
import OpenSkyWorldTesting
import Testing

@MainActor
@Suite(.tags(.gpu), .unlessPlanSkips(.gpu))
struct GameSessionScopeStageTests {
    private static func makeScope(
        files: (any GameFileSource)? = nil
    ) throws -> (scope: GameSessionScope, session: GameSession) {
        let device = try #require(OffscreenRendererFixture.device)
        let view = OffscreenRendererFixture.pausedView(device: device, width: 64, height: 64)
        let gameSession = try GameSession(view: view)
        let scope = GameSessionScope(
            worldData: WorldDataStores(
                scriptFormIDResolver: FormIDResolver(pluginName: "Skyrim.esm", masters: []),
                scriptFileSystem: files
            ),
            cellRunner: nil,
            gameSession: gameSession,
            streamer: CellStreamerFixture.makeStreamer(runner: ManualCellBuildRunner()),
            services: GameAppServices(),
            parts: GameSessionScopeFactories.init(scope:)
        )
        return (scope, gameSession)
    }

    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func aScopeOverAStageBuildsAndStarts() throws {
        let (scope, gameSession) = try Self.makeScope()
        #expect(scope.stage != nil)
        scope.start()
        #expect(gameSession.audio.animationEvents != nil)
        _ = scope.scripts
        _ = scope.inventory
        _ = scope.magic
        _ = scope.effects
        _ = scope.combat
        _ = scope.furniture
    }

    /// The press goes through the gamepad monitor, as a real one does, and a held stick
    /// presses once.
    @Test(.enabled(if: OffscreenRendererFixture.hasMetal4Device))
    func theRightStickPressZoomsTheInventorysItem() throws {
        let item = NIFFixture.file(blocks: [
            .init("NiNode", NIFFixture.niNode(children: [1])),
            .init("BSTriShape", NIFFixture.staticTriangleShape())
        ])
        let (scope, session) = try Self.makeScope(
            files: InMemoryFileSource(files: ["meshes\\a.nif": item])
        )
        scope.start()
        let renderer = try #require(FakeRendererPort())
        let menu = scope.inventoryMenu
        menu.open()
        let clock = ContinuousClock()
        let deadline = clock.now + .seconds(20)
        while !menu.itemPreview.presenter.isShown, clock.now < deadline {
            menu.itemPreview.presenter.preview.show("a.nif")
            menu.itemPreview.presenter.draw(on: renderer)
        }
        #expect(menu.itemPreview.presenter.isShown)

        let monitor = scope.menuRouter.monitor
        monitor.isEnabled = { true }
        var now = 1.0
        func press(_ button: GamepadButton) {
            monitor.simulatedPress = [button]
            monitor.poll(now: now, renderer: renderer, menuMode: scope.menuMode)
            monitor.poll(now: now, renderer: renderer, menuMode: scope.menuMode)
            for _ in 0 ... 10 {
                now += 0.1
                menu.itemPreview.presenter.preview.tick(
                    now: now,
                    lookSetting: 0.5,
                    invertsTilt: false
                )
            }
        }
        press(.rightThumb)
        #expect(menu.itemPreview.presenter.preview.isZoomedIn)
        press(.rightThumb)
        #expect(menu.itemPreview.presenter.preview.zoom == 0)
        press(.rightThumb)
        press(.b)
        #expect(
            menu.itemPreview.presenter.preview.zoom == 0 && menu.isOpen,
            "Cancel zooms out first"
        )
        withExtendedLifetime(session) {}
    }
}
