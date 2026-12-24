// Load-order-wide SHOU and WOOP lookup above RecordIndex, like `SpellStore`. One
// store, because a word of power is only reached through a shout. Each shout's
// SNAM run is joined with the words and `SpellStore` at construction. Decode
// only: no casting, cooldowns, or word unlocking.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

nonisolated public struct ResolvedWordOfPower: Equatable, Sendable {
    public let id: ResolvedFormID
    public let word: WordOfPower
    /// FULL from the plugin's string table, when the store had the tables.
    var localizedName: String?
    /// TNAM from the plugin's string table, when the store had the tables.
    var localizedTranslation: String?

    var editorID: String? {
        word.editorID
    }

    var displayName: String {
        if let localizedName {
            return localizedName
        }
        return switch word.name {
        case let .inline(value): value
        case let .tableID(tableID), let .pluginTableID(tableID, _):
            word.editorID ?? "string #\(tableID)"
        case nil: word.editorID ?? id.description
        }
    }

    /// The word in the plugin's language, such as "Force"; empty when the record has none.
    public var translationText: String {
        if let localizedTranslation {
            return localizedTranslation
        }
        if case let .inline(value) = word.translation {
            return value
        }
        return ""
    }
}

/// One SNAM entry with both of its links chased.
nonisolated public struct ResolvedShoutWord: Sendable {
    public let entry: Shout.Word
    public let word: ResolvedWordOfPower?
    public let spell: ResolvedSpell?

    public var wordName: String {
        guard let entry = entry.word else { return "NULL" }
        return word?.displayName ?? "[UNRESOLVED] \(entry)"
    }

    /// The word in dragon letters, such as "Fus"; empty for a missing word.
    public var dragonName: String {
        entry.word == nil ? "" : word?.displayName ?? ""
    }

    public var spellName: String {
        guard let entry = entry.spell else { return "NULL" }
        return spell?.displayName ?? "[UNRESOLVED] \(entry)"
    }
}

nonisolated public struct ResolvedShout: Sendable {
    public let id: ResolvedFormID
    public let shout: Shout
    public let words: [ResolvedShoutWord]
    /// FULL from the plugin's string table, when the store had the tables.
    public internal(set) var localizedName: String?
    /// DESC from the plugin's string table, when the store had the tables.
    public internal(set) var localizedDescription: String?
    /// MDOB: the static whose model the magic menu shows.
    public internal(set) var menuDisplayObject: ResolvedFormID?

    /// The description the magic menu's card shows; empty when there is none.
    public var descriptionText: String {
        if let localizedDescription {
            return localizedDescription
        }
        if case let .inline(value) = shout.description {
            return value
        }
        return ""
    }

    public var displayName: String {
        if let localizedName {
            return localizedName
        }
        return switch shout.name {
        case let .inline(value): value
        case let .tableID(tableID), let .pluginTableID(tableID, _):
            shout.editorID ?? "string #\(tableID)"
        case nil: shout.editorID ?? id.description
        }
    }
}

nonisolated public struct ShoutStore: Sendable {
    private let index: RecordIndex
    private let shoutTable: ResolvedRecordTable<ResolvedShout>
    private let wordTable: ResolvedRecordTable<ResolvedWordOfPower>

    /// Every winning SHOU identity in the load order.
    public var shouts: [ResolvedFormID: ResolvedShout] {
        shoutTable.values
    }

    /// Every winning WOOP identity in the load order.
    var words: [ResolvedFormID: ResolvedWordOfPower] {
        wordTable.values
    }

    public var skippedRecords: SkippedRecords {
        shoutTable.skipped.merging(wordTable.skipped)
    }

    public init(index: RecordIndex, spells: SpellStore, names: RecordNameLookup = .none) {
        self.index = index
        // Words first: a shout joins against them as it is built.
        let words = ResolvedRecordTable(
            index: index,
            types: ["WOOP"],
            decode: Self.word,
            editorID: \.editorID,
            resolve: { id, word, plugin in
                ResolvedWordOfPower(
                    id: id, word: word, localizedName: names.text(word.name, plugin: plugin),
                    localizedTranslation: names.text(word.translation, plugin: plugin)
                )
            }
        )
        wordTable = words
        shoutTable = ResolvedRecordTable(
            index: index,
            types: ["SHOU"],
            decode: Self.shout,
            editorID: \.editorID,
            resolve: { id, shout, sourcePlugin in
                ResolvedShout(
                    id: id,
                    shout: shout,
                    words: Self.join(
                        shout: shout,
                        sourcePlugin: sourcePlugin,
                        spells: spells,
                        lookup: (words, index)
                    ),
                    localizedName: names.text(shout.name, plugin: sourcePlugin),
                    localizedDescription: names.text(
                        shout.description, plugin: sourcePlugin, kind: .dlstrings
                    ),
                    menuDisplayObject: index.resolvedID(
                        shout.menuDisplayObject, fromPlugin: sourcePlugin
                    )
                )
            }
        )
    }

    public init(index: RecordIndex) {
        self.init(index: index, spells: SpellStore(index: index))
    }

    init(plugins: [(name: String, file: ESMFile)]) {
        self.init(
            index: RecordIndex(
                plugins: plugins,
                recordTypes: ["MGEF", "SPEL", "SCRL", "SHOU", "WOOP"]
            )
        )
    }

    func shout(editorID: String) -> ResolvedShout? {
        shoutTable.value(editorID: editorID)
    }

    /// The shout a plugin's FormID names, such as an entry of an actor's `SPLO` list.
    public func resolve(_ id: FormID, fromPlugin pluginName: String) -> ResolvedShout? {
        index.resolvedID(id, fromPlugin: pluginName).flatMap(shoutTable.value)
    }

    /// Joins one shout's SNAM run against the word index and the spell store.
    /// Public so the text dump gets the same names the store holds.
    public func join(
        shout: Shout,
        sourcePlugin: String,
        spells: SpellStore
    ) -> [ResolvedShoutWord] {
        Self.join(
            shout: shout,
            sourcePlugin: sourcePlugin,
            spells: spells,
            lookup: (wordTable, index)
        )
    }

    private static func join(
        shout: Shout,
        sourcePlugin: String,
        spells: SpellStore,
        lookup: (words: ResolvedRecordTable<ResolvedWordOfPower>, index: RecordIndex)
    ) -> [ResolvedShoutWord] {
        let (words, index) = lookup
        return shout.words.map { entry in
            ResolvedShoutWord(
                entry: entry,
                word: index.resolvedID(entry.word, fromPlugin: sourcePlugin)
                    .flatMap { words.value($0) },
                spell: entry.spell.flatMap { spells.resolve($0, fromPlugin: sourcePlugin) }
            )
        }
    }

    private static func shout(_ indexed: IndexedRecord) throws -> Shout {
        try Shout(record: indexed.record, localized: indexed.localized)
    }

    private static func word(_ indexed: IndexedRecord) throws -> WordOfPower {
        try WordOfPower(record: indexed.record, localized: indexed.localized)
    }
}

nonisolated enum ShoutStoreLoader: Sendable {
    static func load(root: GameDataRoot, baseFile: ESMFile? = nil) -> ShoutStore {
        ShoutStore(plugins: ActivePluginFiles.load(root: root, baseFile: baseFile))
    }
}
