// The Settings page of `quest_journal.swf`. The movie runs the page; a category asks
// the host with `RequestGameplayOptions`, `RequestDisplayOptions`, or
// `RequestAudioOptions` and passes its rows, with `text`, `movieType`, and stepper
// `options` (docs/skyrim/ui/system-menu.md).

import Foundation
public import OpenSkyFormatsSWF
import OpenSkyGameData

nonisolated public enum SettingsMovieBridge: Sendable {
    static let optionsListPath =
        "\(SystemMenuMovieBridge.systemPagePath)/OptionsListsPanel/OptionsLists/List_mc"

    static let categoryListPath = "\(SystemMenuMovieBridge.systemPagePath)/SettingsPanel/List_mc"

    static let requestNames: [String: PlayerSettingGroup] = [
        "RequestGameplayOptions": .gameplay,
        "RequestDisplayOptions": .display,
        "RequestAudioOptions": .audio
    ]

    /// `OptionChange([ID, value])`: a row's own stepper, slider, or check box changed,
    /// as a click, an arrow key, or the Defaults button does.
    static let optionChangeName = "OptionChange"

    static let survivalModePlace = 5
    static let masterVolumeID = 27

    /// The game's `ID` of the row at `place` of `group`, or nil for a row it gives none
    /// (docs/skyrim/ui/system-menu.md). An audio row after the first is `category`.
    static func movieID(
        _ group: PlayerSettingGroup, place: Int, category: AudioMenuCategory?,
        survivalModeCanBeEnabled: Bool
    ) -> Int? {
        switch (group, place) {
        case (.gameplay, survivalModePlace):
            survivalModeCanBeEnabled ? place : nil
        case (.gameplay, 0 ... 11):
            place
        case (.display, 0 ... 5), (.display, 10 ... 13):
            place + 13
        case (.audio, 0):
            masterVolumeID
        case (.audio, _):
            category.map { Int($0.formID) }
        default:
            nil
        }
    }

    /// One engine row of a category. `id` is its movie `ID`, which the movie hands back
    /// in `OptionChange`; nil makes the movie drop the row.
    struct Row: Sendable {
        let id: Int?
        let definition: PlayerSettingDefinition
        let value: Double
    }

    /// The rows of `group`, each at its place on the page.
    @MainActor static func rows(
        of group: PlayerSettingGroup, store: PlayerSettingsStore, survivalModeCanBeEnabled: Bool
    ) -> [Row] {
        let categories = store.catalog.audioCategories
        return store.catalog.definitions(in: group).enumerated().map { place, definition in
            let slider = place - 1
            return Row(
                id: movieID(
                    group, place: place,
                    category: categories.indices.contains(slider) ? categories[slider] : nil,
                    survivalModeCanBeEnabled: survivalModeCanBeEnabled
                ),
                definition: definition, value: store.value(definition.id)
            )
        }
    }

    /// The movie builds a category's rows and passes them in its request. The engine
    /// fills each row's value during the call, because the same script then drops
    /// the rows without an `ID` and draws the list.
    static func register(
        runtime: SWFMovieRuntime,
        onRequest: @escaping @MainActor @Sendable (PlayerSettingGroup) -> [Row],
        onChange: @escaping @MainActor @Sendable (Int, Double) -> Void
    ) {
        for (name, group) in requestNames {
            runtime.registerHostFunction(name) { call in
                let rows = MainActor.assumeIsolated { onRequest(group) }
                if let list = call.arguments.lazy.compactMap(\.objectValue).first {
                    fill(
                        list, with: rows, addsRows: group == .audio, runtime: call.movie.runtime
                    )
                }
                return .undefined
            }
        }
        runtime.registerHostFunction(optionChangeName) { call in
            guard let change = optionChange(call.arguments) else {
                return .undefined
            }
            MainActor.assumeIsolated { onChange(change.row, change.value) }
            return .undefined
        }
    }

    /// The CLI's way in: each category gets the default values, and changes are dropped.
    /// No game runs, so no global lets the player choose Survival Mode.
    @MainActor public static func registerDefaults(runtime: SWFMovieRuntime) {
        let store = PlayerSettingsStore(persistence: nil)
        register(
            runtime: runtime,
            onRequest: { rows(of: $0, store: store, survivalModeCanBeEnabled: false) },
            onChange: { _, _ in }
        )
    }

    /// Gives the movie row at each place its `ID`, `value`, and `defaultVal`. With
    /// `addsRows`, only the first row is the movie's, and the others are added after it.
    static func fill(
        _ list: AS2Object, with rows: [Row], addsRows: Bool, runtime: AS2Runtime
    ) {
        let own = addsRows ? rows.prefix(1) : rows[...]
        for (entry, row) in zip(list.elements, own) {
            guard let entry = entry.objectValue, let id = row.id else { continue }
            assign(row, id: id, to: entry)
        }
        for row in rows[own.endIndex...] {
            guard let id = row.id else { continue }
            let entry = runtime.makeObject()
            entry.assign(.string(row.definition.title), for: "text")
            entry.assign(.integer(row.definition.kind.movieType), for: "movieType")
            if case let .choice(options) = row.definition.kind {
                entry.assign(
                    .object(runtime.makeArray(options.map(AS2Value.string))), for: "options"
                )
            }
            assign(row, id: id, to: entry)
            list.setElement(.object(entry), at: list.arrayLength ?? 0)
        }
    }

    private static func assign(_ row: Row, id: Int, to entry: AS2Object) {
        entry.assign(.integer(id), for: "ID")
        entry.assign(.number(movieValue(row.value, for: row.definition)), for: "value")
        entry.assign(.number(row.definition.defaultValue), for: "defaultVal")
    }

    /// The row and value of an `OptionChange` call, which passes them as two numbers.
    static func optionChange(_ arguments: [AS2Value]) -> (row: Int, value: Double)? {
        let numbers = arguments.map(number)
        guard numbers.count >= 2, numbers[1].isFinite else { return nil }
        let id = numbers[0]
        guard id.isFinite, id >= 0, id == id.rounded() else { return nil }
        return (Int(id), numbers[1])
    }

    private static func number(_ value: AS2Value) -> Double {
        if case let .number(number) = value {
            return number
        }
        return .nan
    }

    /// The `value` a row shows: checkbox 0 or 1, stepper option index, slider 0 to 1.
    /// The settings store keeps every value in these units already.
    static func movieValue(
        _ value: Double,
        for definition: PlayerSettingDefinition
    ) -> Double {
        definition.clamp(value) ?? definition.defaultValue
    }

    /// The `ID` of each row the options list shows, in row order, and its highlight.
    static func shownRows(runtime: SWFMovieRuntime) -> (ids: [Int], selected: Int)? {
        guard
            let list = runtime.node(atPath: optionsListPath, from: runtime.root),
            let entries = list.object.lookup(MenuMovieEntryList.arrayName)?.property.value
                .objectValue
        else { return nil }
        let ids = entries.elements.compactMap { entry -> Int? in
            guard case let .number(id)? = entry.objectValue?.lookup("ID")?.property.value else {
                return nil
            }
            return Int(exactly: id)
        }
        let selected = InventoryMenuMovieBridge.selectedIndex(
            runtime: runtime,
            atPath: optionsListPath
        )
        return (ids, selected ?? -1)
    }
}
