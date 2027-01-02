// What a started session shows first: a save, a new game, the title screen, or the world.

import OpenSkyAgentControl
import OpenSkyGameData
import OpenSkyLaunch
import OpenSkyMenuAdapters
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyWorldInterface

struct GameSessionOpening {
    let scope: GameSessionScope

    /// After the world data, because the title's logo loads through it.
    func open() {
        let launch = scope.services.launch
        if let continueSlot = launch.continueSlot {
            scope.loadingWorld.coverSessionStart()
            scope.titleMenu.load(continueSlot)
        } else if let newGame = launch.newGame {
            startNewGame(newGame)
        } else if launch.startsOpening {
            // As the title screen does: the quest's first move picks the place to load.
            scope.menuWorld.holdWorldLoading()
            scope.menuWorld.startNewGame(at: .vanilla)
        } else if
            launch.startsAtTitleScreen || scope.playerSettings.store
                .bool(.startAtTitleScreen)
        {
            openTitleScreen()
        } else {
            scope.loadingWorld.coverSessionStart()
        }
    }

    /// A start the load order lacks leaves the player in the world, with the reason shown.
    private func startNewGame(_ newGame: LaunchNewGame) {
        do {
            try scope.menuWorld.newGame.startNewGame(newGame)
        } catch {
            scope.hud.showNotification("New game: \(error.message)")
            scope.loadingWorld.coverSessionStart()
        }
    }

    /// The game plays its logo movie before the title menu. No world loads behind the movie.
    private func openTitleScreen() {
        scope.menuWorld.holdWorldLoading()
        guard scope.playerSettings.store.bool(.startupLogo) else {
            openTitleMenu()
            return
        }
        scope.movieWorld.playStartupLogo { [weak scope] in
            scope.map { Self(scope: $0).openTitleMenu() }
        }
    }

    /// A settings file that could not be read is reported once, over the title menu.
    private func openTitleMenu() {
        scope.titleMenu.open()
        guard let failure = scope.playerSettings.store.takeLoadFailure() else { return }
        let texts = scope.menuWorld.titleSettings
        _ = scope.messages.showMessageBox(
            failure == .controls ? texts.cantLoadControlsText : texts.cantLoadSettingsText
        )
    }
}
