// One setting as a switch, a list, or a slider.

import OpenSkyGameData
import SwiftUI

struct SettingRow: View {
    let definition: PlayerSettingDefinition
    let model: SettingsModel

    var body: some View {
        let value = Binding(
            get: { model.value(definition.id) }, set: { model.set(definition.id, to: $0) }
        )
        switch definition.kind {
        case .toggle:
            Toggle(title, isOn: Binding(
                get: { value.wrappedValue >= 0.5 }, set: { value.wrappedValue = $0 ? 1 : 0 }
            ))
        case let .choice(options):
            Picker(title, selection: value) {
                ForEach(Array(options.enumerated()), id: \.offset) { index, option in
                    Text(Self.plain(option)).tag(Double(index))
                }
            }
        case let .slider(range, step):
            VStack(alignment: .leading) {
                LabeledContent(title) {
                    Text(value.wrappedValue, format: .number.precision(.fractionLength(0 ... 2)))
                }
                Slider(value: value, in: range, step: step) { Text(title) }
            }
        }
    }

    private var title: String {
        Self.plain(definition.title)
    }

    /// A vanilla row's title is a menu token, such as `$Invert Y`.
    private static func plain(_ text: String) -> String {
        text.hasPrefix("$") ? String(text.dropFirst()) : text
    }
}
