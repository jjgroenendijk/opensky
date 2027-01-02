// The settings a player changes before the game starts. They live in the same file as the
// game's own settings menu.

import OpenSkyGameData
import SwiftUI

struct SettingsScreen: View {
    /// The folder with the game's preset files, or nil before the game is copied.
    let installURL: URL?

    @State private var model: SettingsModel

    private static let controls: [PlayerSettingID] = [.lookSensitivity, .invertLook]
    private static let play: [PlayerSettingID] = [
        .masterVolume, .dialogueSubtitles, .generalSubtitles, .crosshair, .compass
    ]

    init(installURL: URL?) {
        self.installURL = installURL
        _model = State(initialValue: SettingsModel(installURL: installURL))
    }

    var body: some View {
        Form {
            NavigationLink("Graphics") {
                GraphicsScreen(model: model)
            }
            section("Controls", Self.controls)
            section("Play", Self.play)
            CacheSection()
        }
        .navigationTitle("Settings")
    }

    private func section(_ title: String, _ ids: [PlayerSettingID]) -> some View {
        Section(title) {
            ForEach(ids.compactMap(model.definition), id: \.id) {
                SettingRow(definition: $0, model: model)
            }
        }
    }
}
