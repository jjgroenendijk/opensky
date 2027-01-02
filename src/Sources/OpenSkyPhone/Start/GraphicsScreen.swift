// The graphics settings: a preset, and each option of it. The start screen and a running
// game open the same page.

import OpenSkyGameData
import SwiftUI

struct GraphicsScreen: View {
    @Bindable var model: SettingsModel

    private static let picture: [PlayerSettingID] = [
        .renderScale, .upscaler, .frameRateCap, .frameInterpolation, .textureBudget
    ]
    private static let effects: [PlayerSettingID] = [
        .shadowLights, .waterDepth, .waterCubeMaps, .terrainNormalMaps, .snowSubsurface,
        .indirectLight, .characterLight, .lightAnimation
    ]

    var body: some View {
        Form {
            Section {
                Picker("Preset", selection: $model.preset) {
                    if model.preset == nil {
                        Text("Custom").tag(SettingsModel.Preset?.none)
                    }
                    ForEach(model.presets, id: \.self) {
                        Text($0.title).tag(SettingsModel.Preset?.some($0))
                    }
                }
            } footer: {
                Text(
                    "The iPhone preset is made for this phone. The others are the game's own "
                        + "PC presets, and they run slower."
                )
            }
            section("Picture", Self.picture)
            ForEach(GraphicsGroup.allCases, id: \.self) { group in
                Section(group.title) {
                    ForEach(options(group), id: \.id) { OptionRow(option: $0, model: model) }
                }
            }
            section("More effects", Self.effects)
            Section {} footer: {
                Text("A new cell grid or terrain distance can need a new start of the game.")
            }
        }
        .navigationTitle("Graphics")
    }

    private func options(_ group: GraphicsGroup) -> [GraphicsOption] {
        GraphicsOptions.all.filter { $0.group == group && $0.unavailableReason == nil }
    }

    private func section(_ title: String, _ ids: [PlayerSettingID]) -> some View {
        Section(title) {
            ForEach(ids.compactMap(model.definition), id: \.id) {
                SettingRow(definition: $0, model: model)
            }
        }
    }
}

/// An option of the game's preset files: a switch, or the values the presets use.
private struct OptionRow: View {
    let option: GraphicsOption
    let model: SettingsModel

    var body: some View {
        let value = Binding(
            get: { model.value(option.id) }, set: { model.set(option.id, to: $0) }
        )
        if option.isToggle {
            Toggle(option.title, isOn: Binding(
                get: { value.wrappedValue >= 0.5 }, set: { value.wrappedValue = $0 ? 1 : 0 }
            ))
        } else {
            Picker(option.title, selection: value) {
                ForEach(model.choices(option), id: \.value) {
                    Text($0.title).tag($0.value)
                }
            }
        }
    }
}

/// The page over a running game, with a button to go back.
struct InGameGraphics: View {
    let model: SettingsModel
    let onDone: () -> Void

    var body: some View {
        NavigationStack {
            GraphicsScreen(model: model)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("Done", action: onDone) }
        }
        .preferredColorScheme(.dark)
    }
}
