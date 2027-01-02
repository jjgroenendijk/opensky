// The graphics preset of the iPhone: the game's own Low preset, and below it where a phone
// needs less. Why each value: docs/opensky/decisions/ios-app.md#graphics.

import Foundation

nonisolated public enum PhoneGraphics {
    public static let title = "iPhone"

    /// The values that differ from `Low.ini`, or that no file of the game has.
    static let changes: [PlayerSettingID: Double] = [
        .renderScale: 1, // 50%
        .upscaler: 1, // spatial
        .frameRateCap: 1, // 30 fps
        .ambientOcclusion: 0,
        .depthOfField: 0,
        .focusShadows: 0,
        .shadowLights: 0,
        .snowSubsurface: 0,
        .waterDepth: 0
    ]

    public static func values(files: GraphicsPresetFiles) -> [PlayerSettingID: Double] {
        files.values(.low).merging(changes) { $1 }
    }

    @MainActor
    public static func apply(files: GraphicsPresetFiles, to store: PlayerSettingsStore) {
        for (id, value) in values(files: files).sorted(by: { $0.key < $1.key }) {
            store.set(id, to: value)
        }
    }

    @MainActor
    public static func isCurrent(
        files: GraphicsPresetFiles,
        in store: PlayerSettingsStore
    ) -> Bool {
        values(files: files).allSatisfy { abs(store.value($0) - $1) < 0.0001 }
    }
}

/// One value a player can pick for a number option, such as a shadow distance.
nonisolated public struct GraphicsChoice: Equatable, Sendable {
    public let title: String
    public let value: Double
}

nonisolated extension GraphicsPresetFiles {
    /// The cell grids to pick from. The game's preset files do not set this option.
    private static let grids: [Double] = [3, 5, 7]

    /// The values the presets give `option`, smallest first, named by their presets. A value
    /// that no preset has keeps its place, so the player sees what is set now.
    public func choices(_ option: GraphicsOption, current: Double) -> [GraphicsChoice] {
        var names: [Double: [String]] = [:]
        for preset in GraphicsPreset.allCases {
            if let value = files[preset].flatMap({ GraphicsOptions.value(option, in: $0) }) {
                names[value, default: []].append(preset.title)
            }
        }
        if option.id == .gridsToLoad {
            names = Dictionary(uniqueKeysWithValues: Self.grids.map { ($0, []) })
        }
        names[current, default: []] += []
        return names.sorted { $0.key < $1.key }.map { value, presets in
            let number = value.formatted(.number.precision(.fractionLength(0 ... 2)))
            let title = presets.isEmpty
                ? number : "\(number) (\(presets.joined(separator: ", ")))"
            return GraphicsChoice(title: title, value: value)
        }
    }
}
