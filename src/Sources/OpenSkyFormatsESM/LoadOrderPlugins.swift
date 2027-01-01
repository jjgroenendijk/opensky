// Every active plugin, read as one load order. A store walks a record type
// across all plugins, lowest priority first, and the last plugin that has a
// record wins. Records decode straight into the load-order FormID space
// (`RecordDecodeScope`). Rules: docs/skyrim/formats/formid.md#load-order-space.

import Foundation
public import OpenSkyFormatsCore

/// One active plugin and the translation of its FormIDs into the load-order space.
nonisolated public struct LoadOrderPlugin: Sendable {
    public let name: String
    public let file: ESMFile
    /// 0 is the first plugin, normally `Skyrim.esm`.
    public let position: Int
    public let translation: FormIDTranslation

    public var localized: Bool {
        file.isLocalized
    }

    /// A master file by its name or by its header flag.
    var isMaster: Bool {
        let type = URL(filePath: name).pathExtension.lowercased()
        return type == "esm" || type == "esl" || file.tes4.flags.contains(.esm)
    }

    /// The load-order FormID of a record this plugin holds.
    public func formID(of record: ESMRecord) -> FormID {
        translation(FormID(stored: record.formID))
    }

    /// Runs a decode of this plugin's records in the load-order space. A table ID
    /// of a later plugin remembers the plugin, because its string tables hold the text.
    public func decode<Value>(_ body: () throws -> Value) rethrows -> Value {
        var translate: RecordDecodeScope.Translate?
        if !translation.isIdentity {
            let translation = translation
            translate = { raw in translation.translate(raw) }
        }
        return try RecordDecodeScope.decoding(
            translate: translate, stringPlugin: position > 0 ? name : nil,
            conditions: translation.isIdentity ? nil : translation, body
        )
    }
}

/// One plugin's record, decoded on demand into the load-order space.
nonisolated public struct LoadOrderRecord: Sendable {
    public let record: ESMRecord
    public let plugin: LoadOrderPlugin

    public var position: Int {
        plugin.position
    }

    public var localized: Bool {
        plugin.localized
    }

    /// The record's own FormID in the load-order space.
    public var formID: FormID {
        plugin.formID(of: record)
    }

    public func decode<Value>(_ decode: (ESMRecord) throws -> Value) rethrows -> Value {
        try plugin.decode { try decode(record) }
    }
}

nonisolated public struct LoadOrderPlugins: Sendable {
    /// The FormID space every value is numbered in.
    public let space: FormIDResolver
    /// Lowest priority first.
    public let plugins: [LoadOrderPlugin]

    /// - Parameter space: the target space. Nil picks the load order of
    ///   `plugins`, or for one plugin its own space, so nothing moves.
    public init(_ plugins: [(name: String, file: ESMFile)], space: FormIDResolver? = nil) {
        var skipped = SkippedRecords()
        let resolvers = plugins.map {
            FormIDResolver(pluginName: $0.name, masters: $0.file.masters(noting: &skipped))
        }
        let space = space ?? (plugins.count == 1
            ? resolvers[0] : ESMFile.loadOrder(plugins))
        self.space = space
        self.plugins = zip(plugins, resolvers).enumerated().map { position, pair in
            LoadOrderPlugin(
                name: pair.0.name,
                file: pair.0.file,
                position: position,
                translation: FormIDTranslation(source: pair.1, target: space)
            )
        }
    }

    /// The plugins as the stores that take a plain list read them.
    public var files: [(name: String, file: ESMFile)] {
        plugins.map { ($0.name, $0.file) }
    }

    /// One plugin in its own FormID space. The name only keys `GlobalStore` keys.
    public init(file: ESMFile, name: String = "") {
        self.init([(name, file)])
    }

    /// Decoded `type` records in first-seen order. A later record that does not
    /// decode keeps the earlier version.
    public func decodeRecords<Value>(
        of type: FourCC,
        skipped: inout SkippedRecords,
        using decode: (ESMRecord) throws -> Value?
    ) -> [Value] {
        decodeRecords(of: type, skipped: &skipped, using: { (record: ESMRecord, _: Bool) in
            try decode(record)
        })
    }

    /// The same, for a decoder that needs the TES4 localized flag of the record's plugin.
    public func decodeRecords<Value>(
        of type: FourCC,
        skipped: inout SkippedRecords,
        using decode: (ESMRecord, Bool) throws -> Value?
    ) -> [Value] {
        let decoded = decodedRecords(of: type, skipped: &skipped) { try decode($0, $1.localized) }
        return decoded.order.compactMap { decoded.values[$0] }
    }

    /// Decoded `type` records keyed by load-order FormID.
    public func indexRecords<Value>(
        of type: FourCC,
        skipped: inout SkippedRecords,
        using decode: (ESMRecord) throws -> Value?
    ) -> [UInt32: Value] {
        indexRecords(of: type, skipped: &skipped, using: { (record: ESMRecord, _: Bool) in
            try decode(record)
        })
    }

    public func indexRecords<Value>(
        of type: FourCC,
        skipped: inout SkippedRecords,
        using decode: (ESMRecord, Bool) throws -> Value?
    ) -> [UInt32: Value] {
        indexPluginRecords(of: type, skipped: &skipped) { try decode($0, $1.localized) }
    }

    /// The same, for a decoder that keeps the plugin, such as its `translation`
    /// for conditions, which stay as written.
    public func indexPluginRecords<Value>(
        of type: FourCC,
        skipped: inout SkippedRecords,
        using decode: (ESMRecord, LoadOrderPlugin) throws -> Value?
    ) -> [UInt32: Value] {
        let decoded = decodedRecords(of: type, skipped: &skipped, using: decode)
        return Dictionary(uniqueKeysWithValues: decoded.values.map { ($0.key.rawValue, $0.value) })
    }

    func decodedRecords<Value>(
        of type: FourCC,
        skipped: inout SkippedRecords,
        using decode: (ESMRecord, LoadOrderPlugin) throws -> Value?
    ) -> (order: [FormID], values: [FormID: Value]) {
        let records = liveRecordsByPlugin(of: type, skipped: &skipped)
        let results = zip(plugins, records).map { plugin, list in
            plugin.decode { list.map { record in Result { try decode(record, plugin) } } }
        }
        return merged(records: records, results: results, type: type, skipped: &skipped)
    }

    /// Every plugin's decoded version of each `type` record, lowest priority first,
    /// for data the game reads from every plugin, such as the `WRLD` `RNAM` lists.
    public func decodeEveryVersion<Value>(
        of type: FourCC,
        skipped: inout SkippedRecords,
        using decode: (ESMRecord) throws -> Value
    ) -> [UInt32: [Value]] {
        var versions: [UInt32: [Value]] = [:]
        for (plugin, list) in zip(plugins, liveRecordsByPlugin(of: type, skipped: &skipped)) {
            for record in list {
                do {
                    let value = try plugin.decode { try decode(record) }
                    versions[plugin.formID(of: record).rawValue, default: []].append(value)
                } catch {
                    skipped.note(type, error: error)
                }
            }
        }
        return versions
    }

    /// Each plugin's live `type` records, lowest priority first.
    func liveRecordsByPlugin(of type: FourCC, skipped: inout SkippedRecords) -> [[ESMRecord]] {
        plugins.map { $0.file.liveRecords(of: type, skipped: &skipped) }
    }

    /// Lays the decoded records over each other in load order: a later plugin's
    /// value replaces an earlier one, and a failed decode keeps the earlier one.
    func merged<Value>(
        records: [[ESMRecord]],
        results: [[Result<Value?, any Error>]],
        type: FourCC,
        skipped: inout SkippedRecords
    ) -> (order: [FormID], values: [FormID: Value]) {
        var order: [FormID] = []
        var values: [FormID: Value] = [:]
        for (plugin, (list, decoded)) in zip(plugins, zip(records, results)) {
            for (record, result) in zip(list, decoded) {
                let value: Value?
                switch result {
                case let .success(decoded): value = decoded
                case let .failure(error):
                    skipped.note(type, error: error)
                    continue
                }
                guard let value else { continue }
                if values.updateValue(value, forKey: plugin.formID(of: record)) == nil {
                    order.append(plugin.formID(of: record))
                }
            }
        }
        return (order, values)
    }
}
