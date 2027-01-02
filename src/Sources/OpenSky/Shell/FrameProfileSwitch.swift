// The "Record frame profile" setting starts and stops a frame profile recording of the
// running game, and starts one when a game begins with it on
// (docs/opensky/tools/frame-profiler.md).

import AppKit
import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyPlay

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
        game.run.recordFrameProfile(store.bool(.frameProfiler))
    }
}
