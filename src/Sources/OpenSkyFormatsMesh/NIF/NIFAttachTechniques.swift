// The attach techniques an art model names in its root's `AttachT` strings.
// Rules: docs/skyrim/formats/art-objects.md#attach-techniques.

import Foundation

/// One `AttachT` entry after the race override and the `&` split.
nonisolated public struct AttachTechnique: Equatable, Sendable {
    public static let particleArrayOnHand = "PArrayOnHand"

    public let name: String
    public let argument: String?

    init(name: String, argument: String?) {
        self.name = name
        self.argument = argument
    }

    /// The first `&` splits the entry only when a character follows it.
    public init(entry: String) {
        if
            let split = entry.firstIndex(of: "&"),
            entry.index(after: split) < entry.endIndex
        {
            name = String(entry[..<split])
            argument = String(entry[entry.index(after: split)...])
        } else {
            name = entry
            argument = nil
        }
    }

    /// Technique names likely ignore case in the game's name table.
    public func isNamed(_ technique: String) -> Bool {
        name.caseInsensitiveCompare(technique) == .orderedSame
    }

    /// The entry a race keyword puts in place of `entry`. A keyword whose editor ID starts
    /// with `AttachT_`, then the entry with `%SPC%`, `%LBR%`, and `%RBR%` for a space, `[`,
    /// and `]`, then one skipped character, gives the rest as the new entry. The first
    /// match wins; a keyword with nothing after the skipped character is no override.
    public static func overridden(_ entry: String, raceKeywords: [String]) -> String {
        let prefix = "AttachT_" + entry
            .replacingOccurrences(of: " ", with: "%SPC%")
            .replacingOccurrences(of: "[", with: "%LBR%")
            .replacingOccurrences(of: "]", with: "%RBR%")
        for keyword in raceKeywords where keyword.hasPrefix(prefix) {
            let rest = keyword.dropFirst(prefix.count).dropFirst()
            return rest.isEmpty ? entry : String(rest)
        }
        return entry
    }

    /// The techniques of `entries`, each after its race override.
    public static func resolve(_ entries: [String], raceKeywords: [String] = []) -> [Self] {
        entries.map { Self(entry: overridden($0, raceKeywords: raceKeywords)) }
    }
}

nonisolated extension NIFFile {
    /// The root's `AttachT` entries. Only a strings array counts; a single string named
    /// `AttachT` is ignored.
    public var attachTechniqueEntries: [String] {
        for extra in rootExtraData where extra.name == "AttachT" {
            if case let .strings(entries) = extra.value { return entries }
        }
        return []
    }
}
