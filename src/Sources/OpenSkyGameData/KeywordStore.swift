// Load-order-wide KYWD lookup above RecordIndex. All raw FormIDs are resolved
// relative to the plugin that contained them; callers never carry hardcoded
// vanilla keyword IDs.

import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import Synchronization

nonisolated public struct ResolvedKeyword: Equatable, Sendable {
    public let id: ResolvedFormID
    public let keyword: Keyword
    public let sourcePlugin: String
}

nonisolated public struct KeywordStore: Sendable {
    private let index: RecordIndex
    private let table: ResolvedRecordTable<ResolvedKeyword>
    /// Each form's resolved `KWDA` list, decoded once: a record's fields are compressed,
    /// and a quest's alias fill asks about the same forms many times.
    private let lists = KeywordListCache()

    public var skippedRecords: SkippedRecords {
        table.skipped
    }

    public init(index: RecordIndex) {
        self.index = index
        table = ResolvedRecordTable(
            index: index,
            types: ["KYWD"],
            decode: { try Keyword(record: $0.record) },
            editorID: \.editorID,
            resolve: { ResolvedKeyword(id: $0, keyword: $1, sourcePlugin: $2) }
        )
    }

    public init(plugins: [(name: String, file: ESMFile)]) {
        self.init(index: RecordIndex(plugins: plugins, recordTypes: ["KYWD"]))
    }

    /// The record type of an indexed form, such as `NPC_` for an actor base.
    public func recordType(of form: ResolvedFormID) -> FourCC? {
        guard case let .record(indexed) = index.lookup(form) else { return nil }
        return indexed.record.type
    }

    /// The `DEST` group of an indexed base form, decoded on each call. Nil when the
    /// record has none or is not indexed.
    public func destructible(of form: ResolvedFormID) -> Destructible? {
        guard case let .decoded(value, _) = index.decodeIndexed(form, using: { indexed in
            try Self.destructible(in: indexed.record, localized: indexed.localized)
        }) else { return nil }
        return value
    }

    /// A record's `DEST` group through its own decoder where it has one.
    static func destructible(in record: ESMRecord, localized: Bool) throws -> Destructible? {
        switch record.type {
        case "NPC_":
            return try ActorBase(record: record, localized: localized).details.destructible
        case "PROJ":
            return try Projectile(record: record, localized: localized).details.destructible
        case let type where ModelBase.supportedTypes.contains(type):
            return try ModelBase(record: record, localized: localized).details.destructible
        default:
            var fields = try RecordFields(record: record, type: record.type, localized: localized)
            return fields.destructible()
        }
    }

    /// The `OBND` box of an indexed base form. Nil when the record has none or is not
    /// indexed.
    public func bounds(of form: ResolvedFormID) -> ObjectBounds? {
        fields(of: form) { $0.bounds() }
    }

    /// The model of an indexed base form, as the record writes it. Nil when it has none or is
    /// not indexed.
    public func modelPath(of form: ResolvedFormID) -> String? {
        fields(of: form) { $0.model()?.path }
    }

    private func fields<Value>(
        of form: ResolvedFormID, _ read: (inout RecordFields) -> Value?
    ) -> Value? {
        guard
            case let .decoded(value, _) = index.decodeIndexed(form, using: { indexed in
                var fields = try RecordFields(
                    record: indexed.record, type: indexed.record.type, localized: indexed.localized
                )
                return read(&fields)
            }) else { return nil }
        return value
    }

    public func keyword(_ id: ResolvedFormID) -> ResolvedKeyword? {
        table.value(id)
    }

    public func keyword(editorID: String) -> ResolvedKeyword? {
        table.value(editorID: editorID)
    }

    public func resolvedID(_ id: FormID, fromPlugin pluginName: String) -> ResolvedFormID? {
        index.resolvedID(id, fromPlugin: pluginName)
    }

    public func resolve(_ id: FormID, fromPlugin pluginName: String) -> ResolvedKeyword? {
        guard let resolvedID = resolvedID(id, fromPlugin: pluginName) else { return nil }
        return keyword(resolvedID)
    }

    /// Whether `form` carries `keyword` in its winning KWDA definition. Nil
    /// distinguishes a dangling form or keyword from a real non-membership.
    public func hasKeyword(_ keyword: ResolvedFormID, on form: ResolvedFormID) -> Bool? {
        // The table's id spells the plugin name as the load order does.
        guard let keyword = self.keyword(keyword)?.id, let list = keywords(on: form) else {
            return nil
        }
        return list.contains(keyword)
    }

    /// The script `HasKeyword` on a base form: its own list, and for a magic item also the
    /// lists of its effects. A form without a list has no keyword.
    public func formHasKeyword(_ keyword: ResolvedFormID, on form: ResolvedFormID) -> Bool {
        guard let keyword = self.keyword(keyword)?.id else { return false }
        return ([form] + magicEffects(of: form)).contains { part in
            keywords(on: part)?.contains(keyword) == true
        }
    }

    private func magicEffects(of form: ResolvedFormID) -> [ResolvedFormID] {
        guard
            case let .record(indexed) = index.lookup(form),
            ["SPEL", "SCRL", "ENCH", "ALCH", "INGR"].contains(indexed.record.type),
            let fields = attempt({ try indexed.record.fields() }) else { return [] }
        return fields.compactMap { field in
            guard
                field.type == "EFID",
                let effect = attempt({ try InventoryItemFields.optionalFormID(field) })
            else { return nil }
            return resolvedID(effect, fromPlugin: indexed.sourcePlugin)
        }
    }

    /// The resolved keywords of `form`'s winning record; nil for a form that is not
    /// indexed or whose fields do not decode.
    private func keywords(on form: ResolvedFormID) -> Set<ResolvedFormID>? {
        if let cached = lists.list(of: form) {
            return cached
        }
        guard
            case let .record(indexed) = index.lookup(form),
            let fields = attempt({ try indexed.record.fields() }) else { return nil }
        var list = KeywordList()
        for field in fields {
            guard attempt({ try list.decode(field: field) }) != nil else { return nil }
        }
        let resolved = Set(list.keywords.compactMap {
            resolvedID($0, fromPlugin: indexed.sourcePlugin)
        })
        lists.store(resolved, for: form)
        return resolved
    }

    /// Human-readable reverse view for inspectors. A dangling link remains
    /// visible as its raw FormID instead of disappearing from the dump.
    public func displayString(for id: FormID, fromPlugin pluginName: String) -> String {
        resolve(id, fromPlugin: pluginName)?.keyword.editorID ?? "[UNRESOLVED] \(id)"
    }
}

/// A shared, locked map, so copies of a `KeywordStore` share what one decoded.
nonisolated private final class KeywordListCache: Sendable {
    private let lists = Mutex<[ResolvedFormID: Set<ResolvedFormID>]>([:])

    func list(of form: ResolvedFormID) -> Set<ResolvedFormID>? {
        lists.withLock { $0[form] }
    }

    func store(_ list: Set<ResolvedFormID>, for form: ResolvedFormID) {
        lists.withLock { $0[form] = list }
    }
}
