// Load-order-wide MGEF lookup above RecordIndex. EFID links resolve relative
// to the plugin carrying the magic item, so overrides remain canonical and no
// consumer needs a hardcoded vanilla FormID.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// The links a launch looks up, as the load-order FormIDs that key items and impacts.
nonisolated public struct MagicLaunchLinks: Equatable, Sendable {
    public internal(set) var projectile: FormID?
    public internal(set) var impactDataSet: FormID?
    public internal(set) var dualCastArt: DualCastData.Art?
}

nonisolated public struct ResolvedMagicEffect: Equatable, Sendable {
    public let id: ResolvedFormID
    public let effect: MagicEffect
    public let sourcePlugin: String
    /// FULL from the plugin's string table, when the store had the tables.
    public internal(set) var localizedName: String?
    /// DNAM from the plugin's STRINGS table (not DLSTRINGS), with its `<mag>` tags unfilled.
    public internal(set) var localizedDescription: String?
    /// The `DUAL` the effect names: the art a dual cast uses in place of its own.
    public internal(set) var dualCastArt: DualCastData.Art?
    /// The plugin that wrote the `DUAL`, which its links are relative to.
    public internal(set) var dualCastPlugin: String?
    /// The launch links, which `effect` and `dualCastArt` hold as their plugins wrote them.
    public internal(set) var launch = MagicLaunchLinks()
    /// The `RFCT` hit visuals, whose shader and art come before the effect's own.
    public internal(set) var hitVisuals: VisualEffect?
    /// The plugin that wrote the `RFCT`, which its links are relative to.
    public internal(set) var hitVisualsPlugin: String?
    /// The static that the enchanting menu shows for the effect.
    public internal(set) var menuDisplayObject: ResolvedFormID?

    /// Runtime identity of this record, which is how an active effect names its MGEF.
    public var key: ReferenceKey {
        ReferenceKey(resolved: id)
    }

    public var displayName: String {
        if let localizedName {
            return localizedName
        }
        return switch effect.name {
        case let .inline(value): value
        case let .tableID(id), let .pluginTableID(id, _): effect.editorID ?? "string #\(id)"
        case nil: effect.editorID ?? id.description
        }
    }
}

nonisolated public struct MagicEffectStore: Sendable {
    /// The effect's KWDA entries as runtime identities. A keyword the load
    /// order does not carry is dropped, so the answer is never a superset.
    public func keywordKeys(of effect: ResolvedMagicEffect) -> Set<ReferenceKey> {
        Set(effect.effect.keywords.keywords.compactMap { keyword in
            resolvedID(keyword, fromPlugin: effect.sourcePlugin).map(ReferenceKey.init(resolved:))
        })
    }

    private let index: RecordIndex
    private let table: ResolvedRecordTable<ResolvedMagicEffect>
    /// The same records under the identity the active-effect component keys them by.
    private let effectsByKey: [ReferenceKey: ResolvedMagicEffect]

    var effects: [ResolvedFormID: ResolvedMagicEffect] {
        table.values
    }

    public var skippedRecords: SkippedRecords {
        table.skipped
    }

    public init(index: RecordIndex, names: RecordNameLookup = .none) {
        self.index = index
        table = ResolvedRecordTable(
            index: index,
            types: ["MGEF"],
            decode: Self.decode,
            editorID: \.editorID,
            resolve: { id, effect, plugin in
                var resolved = ResolvedMagicEffect(
                    id: id, effect: effect, sourcePlugin: plugin,
                    localizedName: names.text(effect.name, plugin: plugin),
                    localizedDescription: names.text(effect.description, plugin: plugin)
                )
                let dual = Self.linked(
                    effect.data?.dualCastArt, fromPlugin: plugin, index: index,
                    decode: DualCastData.init(record:)
                )
                resolved.dualCastArt = dual?.record.art
                resolved.dualCastPlugin = dual?.plugin
                resolved.launch = Self.launchLinks(of: effect, plugin: plugin, index: index)
                if let dual {
                    resolved.launch.dualCastArt = dual.record.art?.translated {
                        Self.loadOrderLink($0, fromPlugin: dual.plugin, index: index)
                    }
                }
                resolved.menuDisplayObject = index.resolvedID(
                    effect.menuDisplayObject, fromPlugin: plugin
                )
                let visuals = Self.linked(
                    effect.data?.hitVisuals, fromPlugin: plugin, index: index,
                    decode: VisualEffect.init(record:)
                )
                resolved.hitVisuals = visuals?.record
                resolved.hitVisualsPlugin = visuals?.plugin
                return resolved
            }
        )
        effectsByKey = Dictionary(
            table.values.values.map { ($0.key, $0) },
            uniquingKeysWith: { _, later in later }
        )
    }

    public init(plugins: [(name: String, file: ESMFile)]) {
        self.init(index: RecordIndex(plugins: plugins, recordTypes: ["MGEF", "DUAL", "RFCT"]))
    }

    private static func launchLinks(
        of effect: MagicEffect, plugin: String, index: RecordIndex
    ) -> MagicLaunchLinks {
        MagicLaunchLinks(
            projectile: loadOrderLink(
                effect.data?.projectile, fromPlugin: plugin, index: index
            ),
            impactDataSet: loadOrderLink(
                effect.data?.impactData, fromPlugin: plugin, index: index
            )
        )
    }

    private static func loadOrderLink(
        _ link: FormID?, fromPlugin plugin: String, index: RecordIndex
    ) -> FormID? {
        index.resolvedID(link, fromPlugin: plugin).flatMap {
            index.resolver(ofPlugin: FormIDResolver.loadOrderSpaceName)?.localFormID(of: $0)
        }
    }

    /// The record a link names, with the plugin that wrote it.
    private static func linked<Record>(
        _ link: FormID?, fromPlugin plugin: String, index: RecordIndex,
        decode: (ESMRecord) throws -> Record
    ) -> (record: Record, plugin: String)? {
        guard
            let id = index.resolvedID(link, fromPlugin: plugin),
            case let .decoded(record, source) = index.decode(id, using: decode)
        else { return nil }
        return (record, source)
    }

    public func effect(_ id: ResolvedFormID) -> ResolvedMagicEffect? {
        table.value(id)
    }

    /// The record behind a stored runtime identity, or nil when this load order
    /// no longer carries it — which is what a save written under a different
    /// load order hands back.
    public func effect(key: ReferenceKey) -> ResolvedMagicEffect? {
        effectsByKey[key]
    }

    func effect(editorID: String) -> ResolvedMagicEffect? {
        table.value(editorID: editorID)
    }

    /// The master list the FormIDs inside `effect`'s record, such as its VMAD
    /// properties, are relative to.
    public func sourceResolver(of effect: ResolvedMagicEffect) -> FormIDResolver? {
        index.resolver(ofPlugin: effect.sourcePlugin)
    }

    public func resolvedID(_ id: FormID, fromPlugin pluginName: String) -> ResolvedFormID? {
        index.resolvedID(id, fromPlugin: pluginName)
    }

    public func resolve(_ id: FormID, fromPlugin pluginName: String) -> ResolvedMagicEffect? {
        guard let resolvedID = resolvedID(id, fromPlugin: pluginName) else { return nil }
        return effect(resolvedID)
    }

    public func resolve(
        _ itemEffect: MagicItemEffect,
        fromPlugin pluginName: String
    ) -> ResolvedMagicEffect? {
        resolve(itemEffect.effect, fromPlugin: pluginName)
    }

    /// `effect`'s first associated item, such as a Bound Weapon's `WEAP`.
    public func associatedItem(of effect: ResolvedMagicEffect) -> ResolvedFormID? {
        effect.effect.data?.associatedItem
            .flatMap { resolvedID($0, fromPlugin: effect.sourcePlugin) }
    }

    /// `id` in the load-order FormID space that inventories use.
    public func loadOrderFormID(_ id: ResolvedFormID) -> FormID? {
        index.resolver(ofPlugin: FormIDResolver.loadOrderSpaceName)?.localFormID(of: id)
    }

    public func loadOrderFormID(_ key: ReferenceKey) -> FormID? {
        guard case let .plugin(name, objectID) = key else { return nil }
        return loadOrderFormID(ResolvedFormID(plugin: name, objectID: objectID))
    }

    public func displayString(for id: FormID, fromPlugin pluginName: String) -> String {
        resolve(id, fromPlugin: pluginName)?.displayName ?? "[UNRESOLVED] \(id)"
    }

    private static func decode(_ indexed: IndexedRecord) throws -> MagicEffect {
        let effect = try MagicEffect(
            record: indexed.record,
            localized: indexed.localized
        )
        guard effect.data != nil else {
            throw ESMError.malformed("MGEF has no readable DATA field")
        }
        return effect
    }
}

nonisolated extension MagicItemEffect {
    func resolved(
        fromPlugin pluginName: String,
        using store: MagicEffectStore
    ) -> ResolvedMagicEffect? {
        store.resolve(self, fromPlugin: pluginName)
    }
}

nonisolated enum MagicEffectStoreLoader: Sendable {
    static func load(root: GameDataRoot, baseFile: ESMFile? = nil) -> MagicEffectStore {
        MagicEffectStore(plugins: ActivePluginFiles.load(root: root, baseFile: baseFile))
    }
}
