// The audio menu's category rows and the `[AudioMenu]` slots of SkyrimPrefs.ini that hold
// their values. Rules: docs/skyrim/formats/sound.md#menu-values-and-audiomenu.

import Foundation

/// One audio menu row: a sound category with the show-in-menu flag.
nonisolated public struct AudioMenuCategory: Equatable, Sendable {
    /// The settings key: the editor ID, or the FormID in hex when there is none.
    public let key: String
    /// The load-order FormID, which the `[AudioMenu]` slots name.
    public let formID: UInt32
    /// The category's `FULL`, as the menu gets it, such as `$Effects`.
    public let title: String
    /// `UNAM` / 65535, the menu's Default.
    public let defaultValue: Double

    public init(key: String, formID: UInt32, title: String, defaultValue: Double) {
        self.key = key
        self.formID = formID
        self.title = title
        self.defaultValue = defaultValue
    }

    /// The menu label of a `FULL` text: one that starts with `<ID=` loses its first
    /// 13 characters, and no text gives an empty label.
    public static func label(_ text: String?) -> String {
        guard let text else { return "" }
        return text.hasPrefix("<ID=") ? String(text.dropFirst(13)) : text
    }

    /// The four vanilla rows, for a catalog built before the plugins load.
    public static let vanilla = [
        AudioMenuCategory(
            key: "AudioCategorySFX",
            formID: 0x0172A1,
            title: "$Effects",
            defaultValue: 1
        ),
        AudioMenuCategory(
            key: "AudioCategoryFST", formID: 0x0F5FFC, title: "$Footsteps",
            defaultValue: Double(0xCCCC) / 65535
        ),
        AudioMenuCategory(
            key: "AudioCategoryVOCGeneral", formID: 0x0876BD, title: "$Voice",
            defaultValue: Double(0xCCCC) / 65535
        ),
        AudioMenuCategory(
            key: "AudioCategoryMUS", formID: 0x071E64, title: "$Music",
            defaultValue: Double(0x7FFF) / 65535
        )
    ]
}

/// The 8 `[AudioMenu]` slots: `uID<n>`, a category FormID in decimal, and `fVal<n>`, its
/// menu value.
nonisolated public struct AudioMenuSlots: Equatable, Sendable {
    public static let count = 8

    public struct Slot: Equatable, Sendable {
        public var formID: UInt32
        public var value: Double

        public init(formID: UInt32, value: Double) {
            self.formID = formID
            self.value = value
        }
    }

    public private(set) var slots: [Slot]

    public init(slots: [Slot] = []) {
        let free = Slot(formID: 0, value: 1)
        self.slots = (0 ..< Self.count).map { $0 < slots.count ? slots[$0] : free }
    }

    /// The slots as `ini` holds them; a missing or bad key reads as a free slot.
    public init(ini: INISettings) {
        self.init(slots: (0 ..< Self.count).map { index in
            let formID = (ini.string(section: "AudioMenu", key: "uID\(index)")?.value)
                .flatMap { UInt32($0) } ?? 0
            let value = (ini.float(section: "AudioMenu", key: "fVal\(index)")?.value)
                .map(Double.init) ?? 1
            return Slot(formID: formID, value: value.isFinite ? value : 1)
        })
    }

    /// The game's start: slots naming no menu category are freed, a category with a slot
    /// takes its value, and one without takes the first free slot at its default. A
    /// category with no free slot starts at its default and is never saved.
    public mutating func assign(_ categories: [AudioMenuCategory]) -> [String: Double] {
        let known = Set(categories.map(\.formID))
        for index in slots.indices where !known.contains(slots[index].formID) {
            slots[index] = Slot(formID: 0, value: 1)
        }
        var values: [String: Double] = [:]
        for category in categories {
            if let slot = slots.first(where: { $0.formID == category.formID }) {
                values[category.key] = slot.value
            } else {
                if let free = slots.firstIndex(where: { $0.formID == 0 }) {
                    slots[free] = Slot(formID: category.formID, value: category.defaultValue)
                }
                values[category.key] = category.defaultValue
            }
        }
        return values
    }
}
