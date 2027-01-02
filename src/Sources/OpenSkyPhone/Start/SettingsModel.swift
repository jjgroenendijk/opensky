// The player's settings as the screens show them. During play the store is the running
// game's own.

import Foundation
import Observation
import OpenSkyFormatsCore
import OpenSkyGameData

@Observable
final class SettingsModel {
    /// A preset the player can pick: the one for this phone, or one of the game's own.
    enum Preset: Hashable {
        case phone
        case game(GraphicsPreset)

        var title: String {
            switch self {
            case .phone: PhoneGraphics.title
            case let .game(preset): preset.title
            }
        }
    }

    private static let firstStartKey = "phoneGraphicsApplied"

    private let store: PlayerSettingsStore
    private let files: GraphicsPresetFiles
    /// Counts the changes, so a screen reads the store again.
    private var changes = 0

    /// `installURL` is the folder with the game's preset files, or nil before the copy.
    init(store: PlayerSettingsStore? = nil, installURL: URL?) {
        self.store = store ?? PlayerSettingsStore(
            persistence: attempt { try PlayerSettingsFile.defaultFile() }
        )
        files = installURL.map { GraphicsPresetFiles.load(installURL: $0) }
            ?? GraphicsPresetFiles(files: [:])
    }

    /// Gives a new player the phone's preset, once. Their own changes stay after that.
    static func prepareFirstStart(installURL: URL, defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: firstStartKey) else { return }
        SettingsModel(installURL: installURL).preset = .phone
        defaults.set(true, forKey: firstStartKey)
    }

    var presets: [Preset] {
        [.phone] + GraphicsPreset.allCases.filter { files.files[$0] != nil }.map(Preset.game)
    }

    /// Nil when the values match no preset.
    var preset: Preset? {
        get {
            _ = changes
            return PhoneGraphics.isCurrent(files: files, in: store)
                ? .phone : files.current(in: store).map(Preset.game)
        }
        set {
            switch newValue {
            case .phone: PhoneGraphics.apply(files: files, to: store)
            case let .game(preset): files.apply(preset, to: store)
            case nil: return
            }
            changes += 1
        }
    }

    func definition(_ id: PlayerSettingID) -> PlayerSettingDefinition? {
        store.catalog.definition(id).flatMap { $0.isApplied ? $0 : nil }
    }

    func choices(_ option: GraphicsOption) -> [GraphicsChoice] {
        files.choices(option, current: value(option.id))
    }

    func value(_ id: PlayerSettingID) -> Double {
        _ = changes
        return store.value(id)
    }

    func set(_ id: PlayerSettingID, to value: Double) {
        store.set(id, to: value)
        changes += 1
    }
}
