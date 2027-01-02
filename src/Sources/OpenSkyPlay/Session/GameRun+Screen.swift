// What a running game does when its screen goes away for a while, as on iPhone when the
// player takes a call or switches apps.

import Foundation
import OpenSkyAudio
import OpenSkyGameData
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkySessionAdapters
import OpenSkyWorld

/// The moment the game stopped for the screen, until it goes on.
struct ScreenPause {
    let date: Date
    /// False when agent control had stopped the clock already, so it stays stopped.
    let frozeClock: Bool
}

extension GameRun {
    /// Stops the game time, and opens the pause menu for the player who comes back later.
    public func leaveScreen(opensMenu: Bool = true) {
        guard screenPause == nil else { return }
        // Before the menu opens, because that can start a save of its own.
        let date = Date()
        if opensMenu, !menuMode.isMenuMode {
            dispatcher.apply(.pause, .press)
        }
        screenPause = ScreenPause(date: date, frozeClock: !simulationClock.isFrozen)
        simulationClock.freeze()
    }

    /// Goes on from the moment the game stopped.
    public func returnToScreen() {
        guard let pause = screenPause.take() else { return }
        if pause.frozeClock {
            simulationClock.resume()
        }
        session?.audio.engine?.restartIfStopped()
    }

    /// Returns once the save is on disk, or at once when the game forbids a save now.
    public func saveBeforeSuspension() async {
        guard let session, let pause = screenPause else { return }
        await session.saveGames.saveBeforeSuspension(stoppedAt: pause.date)
    }

    /// Silences the output while the app is off the screen.
    public func stopAudio() {
        session?.audio.engine?.suspend()
    }

    /// Starts the sound again on the output the device has now.
    public func restartAudio() {
        session?.audio.engine?.restart()
    }

    /// Whether the sound runs and what plays, for the device report.
    public var soundSummary: String {
        guard let engine = session?.audio.engine else { return "off" }
        guard engine.isRunning else { return "stopped: \(engine.unavailableReason ?? "no reason")" }
        return (["running"] + engine.sources.map(\.name)).joined(separator: ", ")
    }

    /// Gives back memory the game can load again later.
    public func freeMemory() {
        guard let renderer else { return }
        renderer.textureStreaming.budgetBytes = TextureBudget.reduced(
            renderer.textureStreaming.budgetBytes
        )
        renderer.purgeRetiredResources()
    }
}
