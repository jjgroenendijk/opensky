// Cross-plugin record headers keyed by load-order-independent identity.
// Plugins and groups are each walked once, lowest priority first. A later
// structurally readable record wins; deleted or unreadable records preserve
// the last valid definition.

import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM

nonisolated public struct IndexedRecord: Sendable {
    public let record: ESMRecord
    public let sourcePlugin: String
    public let localized: Bool
}

nonisolated public enum RecordIndexResolution: Equatable, Sendable {
    case nullReference
    case resolved(ResolvedFormID)
    case unavailablePlugin(String)
}

nonisolated public enum RecordIndexLookup: Sendable {
    case record(IndexedRecord)
    case missing(ResolvedFormID)
}

nonisolated public enum RecordIndexDecodeResult<Value> {
    case decoded(Value, sourcePlugin: String)
    case missing(ResolvedFormID)
    case undecodable(ResolvedFormID, error: any Error)
}

extension RecordIndexDecodeResult: Sendable where Value: Sendable {}

nonisolated public struct RecordIndex: Sendable {
    /// Reference data loaded once for the stores and the Asset Browser.
    public static let referenceRecordTypes = Set<FourCC>([
        "KYWD", "FLST", "LCTN", "LCRT", "ECZN", "AACT", "COLL", "DOBJ", "MGEF",
        "SPEL", "SCRL", "ENCH", "SHOU", "WOOP", "LVSP", "DUAL", "EQUP", "AVIF",
        "PERK", "FACT", "RELA", "ASTP", "CONT", "DOOR", "LIGH", "APPA", "MSTT", "WRLD"
    ]).union(keywordedRecordTypes)

    /// Base objects with a `KWDA` list, so `HasKeyword` can read actors and items.
    public static let keywordedRecordTypes: Set<FourCC> = [
        "NPC_", "RACE", "ACTI", "TACT", "FURN", "FLOR", "WEAP", "ARMO", "AMMO", "BOOK",
        "MISC", "ALCH", "INGR", "KEYM", "SLGM"
    ]

    private static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "RecordIndex"
    )

    public private(set) var records: [ResolvedFormID: IndexedRecord] = [:]
    private(set) var collectedRecordCounts: [FourCC: Int] = [:]
    /// Records whose fields do not decode, and malformed groups, by record type.
    public private(set) var skippedRecords = SkippedRecords()
    private var candidates: [ResolvedFormID: [IndexedRecord]] = [:]
    private let resolvers: [String: FormIDResolver]
    /// To the load order, for each plugin whose FormIDs change on the way.
    private let translations: [String: FormIDTranslation]
    private let canonicalPluginNames: [String: String]
    private let pluginPriorities: [String: Int]

    /// `placedTypes` also indexes those types inside cell children groups, where placed
    /// references such as `REFR` and `ACHR` live. Each plugin's cells are walked whole.
    public init(
        plugins: [(name: String, file: ESMFile)],
        recordTypes: Set<FourCC>,
        placedTypes: Set<FourCC> = []
    ) {
        canonicalPluginNames = Dictionary(
            plugins.map { ($0.name.lowercased(), $0.name) },
            uniquingKeysWith: { _, later in later }
        )
        pluginPriorities = Dictionary(
            plugins.enumerated().map { ($0.element.name.lowercased(), $0.offset) },
            uniquingKeysWith: { _, later in later }
        )

        var decodedResolvers: [String: FormIDResolver] = [:]
        var skippedHeaders = SkippedRecords()
        for plugin in plugins {
            do {
                decodedResolvers[plugin.name.lowercased()] = try plugin.file
                    .pluginHeader()
                    .formIDResolver(pluginName: plugin.name)
            } catch {
                skippedHeaders.note("TES4", error: error)
                Self.logger.warning(
                    "Plugin header skipped for \(plugin.name, privacy: .public)"
                )
            }
        }
        let space = ESMFile.loadOrder(plugins)
        translations = decodedResolvers
            .mapValues { FormIDTranslation(source: $0, target: space) }
            .filter { !$0.value.isIdentity }
        decodedResolvers[FormIDResolver.loadOrderSpaceName.lowercased()] = space
        resolvers = decodedResolvers
        skippedRecords = skippedHeaders

        for plugin in plugins {
            add(pluginName: plugin.name, file: plugin.file, recordTypes: recordTypes)
            if !placedTypes.isEmpty {
                addPlaced(pluginName: plugin.name, file: plugin.file, types: placedTypes)
            }
        }
    }

    public func resolve(_ id: FormID, fromPlugin pluginName: String) -> RecordIndexResolution {
        guard let resolver = resolvers[pluginName.lowercased()] else {
            return .unavailablePlugin(pluginName)
        }
        guard let resolved = resolver.resolve(id) else { return .nullReference }
        return .resolved(canonicalize(resolved))
    }

    public func lookup(_ id: ResolvedFormID) -> RecordIndexLookup {
        let canonical = canonicalize(id)
        guard let record = records[canonical] else { return .missing(canonical) }
        return .record(record)
    }

    /// Decodes highest priority first, keeping an earlier valid definition when
    /// a later body is malformed. `.undecodable` carries the winner's error.
    func decode<Value>(
        _ id: ResolvedFormID,
        using decodeRecord: (ESMRecord) throws -> Value
    ) -> RecordIndexDecodeResult<Value> {
        decodeIndexed(id) { try decodeRecord($0.record) }
    }

    /// Variant for decoders that also need the owning plugin's metadata, such as
    /// the TES4 localized flag. A string ID remembers the plugin of its record.
    public func decodeIndexed<Value>(
        _ id: ResolvedFormID,
        using decodeRecord: (IndexedRecord) throws -> Value
    ) -> RecordIndexDecodeResult<Value> {
        let canonical = canonicalize(id)
        guard let definitions = candidates[canonical] else { return .missing(canonical) }
        var firstError: (any Error)?
        for definition in definitions.reversed() {
            do {
                let value = try RecordDecodeScope.decoding(
                    translate: nil,
                    stringPlugin: definition.localized ? definition.sourcePlugin : nil,
                    conditions: translations[definition.sourcePlugin.lowercased()]
                ) { try decodeRecord(definition) }
                return .decoded(value, sourcePlugin: definition.sourcePlugin)
            } catch {
                firstError = firstError ?? error
            }
        }
        return .undecodable(canonical, error: firstError ?? ESMError.malformed("no definition"))
    }

    /// Winning identities of `types`, lowest plugin priority first, so the last
    /// write into an editor-ID map is the definition the load order prefers.
    public func orderedRecordIDs(of types: Set<FourCC>) -> [ResolvedFormID] {
        records.keys
            .filter { records[$0].map { types.contains($0.record.type) } ?? false }
            .sorted(by: precedes)
    }

    /// The master list of a loaded plugin, or nil for a plugin not in the index.
    public func resolver(ofPlugin pluginName: String) -> FormIDResolver? {
        resolvers[pluginName.lowercased()]
    }

    public func resolvedID(_ id: FormID?, fromPlugin pluginName: String) -> ResolvedFormID? {
        guard let id, case let .resolved(resolved) = resolve(id, fromPlugin: pluginName) else {
            return nil
        }
        return resolved
    }

    func count(of type: FourCC) -> Int {
        records.values.count { $0.record.type == type }
    }

    public func priority(ofPlugin pluginName: String) -> Int {
        pluginPriorities[pluginName.lowercased()] ?? -1
    }

    /// Structurally readable records seen before override identities collapse.
    func collectedCount(of type: FourCC) -> Int {
        collectedRecordCounts[type, default: 0]
    }

    /// Every structurally readable definition of a type in load order. Most
    /// stores consume only `records`, where overrides collapse by identity;
    /// DOBJ consumes every definition because its overrides merge by tag.
    public func definitions(of type: FourCC) -> [IndexedRecord] {
        candidates.values
            .flatMap(\.self)
            .filter { $0.record.type == type }
            .sorted { left, right in
                let leftPriority = priority(ofPlugin: left.sourcePlugin)
                let rightPriority = priority(ofPlugin: right.sourcePlugin)
                if leftPriority != rightPriority {
                    return leftPriority < rightPriority
                }
                return left.record.formID < right.record.formID
            }
    }

    private mutating func add(
        pluginName: String,
        file: ESMFile,
        recordTypes: Set<FourCC>
    ) {
        guard let resolver = resolvers[pluginName.lowercased()] else { return }
        let localized = file.isLocalized
        for group in file.topGroups {
            guard let type = group.recordType, recordTypes.contains(type) else { continue }
            for record in records(in: group) where !record.isDeleted && record.type == type {
                insert(record, pluginName: pluginName, resolver: resolver, localized: localized)
            }
        }
    }

    private mutating func addPlaced(pluginName: String, file: ESMFile, types: Set<FourCC>) {
        guard let resolver = resolvers[pluginName.lowercased()] else { return }
        let localized = file.isLocalized
        let cellGroups = file.topGroups
            .filter { $0.recordType == "CELL" || $0.recordType == "WRLD" }
        for group in cellGroups {
            var found: [ESMRecord] = []
            Self.collect(types, in: group, into: &found)
            for record in found {
                insert(record, pluginName: pluginName, resolver: resolver, localized: localized)
            }
        }
    }

    private static func collect(
        _ types: Set<FourCC>, in group: ESMGroup, into found: inout [ESMRecord]
    ) {
        guard let children = attempt({ try group.children() }) else { return }
        for child in children {
            switch child {
            case let .record(record):
                if types.contains(record.type), !record.isDeleted {
                    found.append(record)
                }
            case let .group(nested):
                collect(types, in: nested, into: &found)
            }
        }
    }

    private mutating func insert(
        _ record: ESMRecord, pluginName: String, resolver: FormIDResolver, localized: Bool
    ) {
        do {
            _ = try record.fields()
        } catch {
            skippedRecords.note(record.type, error: error)
            return
        }
        guard let resolved = resolver.resolve(FormID(record.formID)) else { return }
        collectedRecordCounts[record.type, default: 0] += 1
        let canonical = canonicalize(resolved)
        let entry = IndexedRecord(record: record, sourcePlugin: pluginName, localized: localized)
        candidates[canonical, default: []].append(entry)
        records[canonical] = entry
    }

    /// A top group's records, and the interior cells two block levels down. Cell children
    /// groups are not entered: their references belong to the cell loader.
    private mutating func records(in group: ESMGroup) -> [ESMRecord] {
        skippedRecords.children(of: group).flatMap { child -> [ESMRecord] in
            switch child {
            case let .record(record):
                return [record]
            case let .group(nested):
                guard nested.kind == .interiorCellBlock || nested.kind == .interiorCellSubBlock
                else { return [] }
                return records(in: nested)
            }
        }
    }

    private func canonicalize(_ id: ResolvedFormID) -> ResolvedFormID {
        ResolvedFormID(
            plugin: canonicalPluginNames[id.plugin.lowercased()] ?? id.plugin,
            objectID: id.objectID
        )
    }
}

nonisolated enum RecordIndexLoader: Sendable {
    static func load(
        root: GameDataRoot,
        baseFile: ESMFile? = nil,
        recordTypes: Set<FourCC> = RecordIndex.referenceRecordTypes
    ) -> RecordIndex {
        RecordIndex(
            plugins: ActivePluginFiles.load(root: root, baseFile: baseFile),
            recordTypes: recordTypes
        )
    }
}
