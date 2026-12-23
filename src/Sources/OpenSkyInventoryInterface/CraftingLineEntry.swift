// The line under the crafting menu's card, such as `Requires: Leather (1), 4 Iron Ingot`.
// See docs/skyrim/items/crafting.md#the-line-under-the-card.

import Foundation

/// One entry of the line: a component, or a place the player fills with a choice.
nonisolated public struct CraftingLineEntry: Equatable, Sendable {
    public let name: String
    public let needed: Int
    public let owned: Int
    /// The recipe stations print how many the player owns.
    public let printsOwned: Bool

    public init(component name: String, needed: Int, owned: Int) {
        self.name = name
        self.needed = needed
        self.owned = owned
        printsOwned = true
    }

    /// A place of the enchanter or the lab: the chosen thing's name, or the general word.
    public init(choice: String?, empty: String) {
        name = choice ?? empty
        needed = 1
        owned = choice == nil ? 0 : 1
        printsOwned = false
    }

    public var isMet: Bool {
        owned >= needed
    }

    public var text: String {
        let count = needed > 1 ? "\(needed) " : ""
        let held = printsOwned && owned > 0 ? " (\(owned))" : ""
        return count + name + held
    }

    /// The whole line as the HTML of its text field. An entry's colour covers its comma.
    public static func html(title: String, entries: [Self]) -> String {
        let parts = entries.enumerated().map { index, entry in
            let text = escaped(entry.text) + (index < entries.count - 1 ? ", " : "")
            return "<font color='\(entry.isMet ? "#FFFFFF" : "#777777")'>\(text)</font>"
        }
        return "\(escaped(title)): " + parts.joined()
    }

    private static func escaped(_ text: String) -> String {
        text.replacingOccurrences(of: "&", with: "&amp;")
            .replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;")
    }
}
