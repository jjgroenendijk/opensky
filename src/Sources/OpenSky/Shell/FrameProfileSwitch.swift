// The "Record frame profile" setting starts and stops a frame profile recording of the
// running game, and starts one when a game begins with it on
// (docs/opensky/tools/frame-profiler.md).

import AppKit
import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkySessionInterface

final class FrameProfileSwitch {
    /// The Settings page posts this after it changes the setting.
    static let settingChanged = Notification.Name("OpenSkyFrameProfileSettingChanged")

    private let currentGame: () -> GameViewController?

    init(currentGame: @escaping () -> GameViewController?) {
        self.currentGame = currentGame
        NotificationCenter.default.addObserver(
            self, selector: #selector(applySetting), name: Self.settingChanged, object: nil
        )
    }

    @objc private func applySetting() {
        guard let game = currentGame() else { return }
        // Read from the file, which the Settings page has just written.
        let store =
            PlayerSettingsStore(persistence: attempt { try PlayerSettingsFile.defaultFile() })
        Self.apply(store.bool(.frameProfiler), to: game.session)
    }

    /// Records into `~/Library/Logs/OpenSky/frame-profile/`, because the app knows no checkout.
    static func apply(_ on: Bool, to session: GameSessionScope?) {
        guard let session else { return }
        attempt { try session.agentWorld.perform(.profile(on: on, out: nil)) }
    }
}
