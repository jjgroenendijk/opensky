// Load-order-wide FACT lookup above RecordIndex, plus the joins consumers
// would otherwise redo: memberships and relations resolved to factions.
// Hostility, crime and trade rules read this store; none live here.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

nonisolated public struct ResolvedFaction: Equatable, Sendable {
    public let id: ResolvedFormID
    public let faction: Faction
    public let sourcePlugin: String
    /// The `FULL` text of a localized plugin, from its string table.
    var localizedName: String?

    var editorID: String? {
        faction.editorID
    }

    public var displayName: String {
        localizedName ?? faction.displayName
    }

    /// The name the game shows, empty for a faction without one.
    public var gameName: String {
        if case let .inline(name) = faction.name {
            return name
        }
        return localizedName ?? ""
    }
}

/// One SNAM membership after the store resolved its link: the faction record
/// when the load order carries it, the raw link when it does not, and the rank
/// the actor holds.
nonisolated public struct ResolvedFactionMembership: Equatable, Sendable {
    public let rawFaction: FormID
    public let faction: ResolvedFaction?
    public let rank: Int8

    var isResolved: Bool {
        faction != nil
    }

    var displayName: String {
        faction?.displayName ?? "[UNRESOLVED] \(rawFaction)"
    }
}

nonisolated public struct FactionStore: Sendable {
    private let index: RecordIndex
    private let table: ResolvedRecordTable<ResolvedFaction>
    private let factionsByKey: [ReferenceKey: ResolvedFaction]

    var factions: [ResolvedFormID: ResolvedFaction] {
        table.values
    }

    public var skippedRecords: SkippedRecords {
        table.skipped
    }

    /// The faction the `GFAC` default object names, which tells a guard from
    /// other crime-faction members. Vanilla names `IsGuardFaction`. Nil without
    /// a `GFAC` entry, where nobody is a guard.
    public private(set) var guardFaction: ResolvedFaction?
    /// A vampire feed on its members is no crime: the `VFNC` default object.
    public private(set) var vampireFeedNoCrimeFaction: ReferenceKey?

    /// Every faction the load order carries, ordered by identity so a caller
    /// that prints or counts them gets the same answer on every run.
    public var sortedFactions: [ResolvedFaction] {
        factions.values.sorted {
            $0.id.plugin.caseInsensitiveCompare($1.id.plugin) == .orderedSame
                ? $0.id.objectID < $1.id.objectID
                : $0.id.plugin.localizedCaseInsensitiveCompare($1.id.plugin) == .orderedAscending
        }
    }

    var vendorFactions: [ResolvedFaction] {
        sortedFactions.filter(\.faction.isVendor)
    }

    var crimeFactions: [ResolvedFaction] {
        sortedFactions.filter(\.faction.tracksCrime)
    }

    public init(index: RecordIndex, names: RecordNameLookup = .none) {
        self.index = index
        let table = ResolvedRecordTable(
            index: index,
            types: ["FACT"],
            decode: { try Faction(record: $0.record, localized: $0.localized) },
            editorID: \.editorID,
            resolve: { id, faction, sourcePlugin in
                ResolvedFaction(
                    id: id, faction: faction, sourcePlugin: sourcePlugin,
                    localizedName: names.text(faction.name, plugin: sourcePlugin)
                )
            }
        )
        self.table = table
        factionsByKey = Dictionary(
            table.values.values.map { (ReferenceKey(resolved: $0.id), $0) },
            uniquingKeysWith: { _, later in later }
        )
        let defaults = DefaultObjectStore(index: index)
        guardFaction = defaults.object(tag: "GFAC").flatMap { table.value($0) }
        vampireFeedNoCrimeFaction = defaults.object(tag: "VFNC").map(ReferenceKey.init(resolved:))
    }

    /// The guard faction as the runtime identity memberships are keyed by.
    public var guardFactionKey: ReferenceKey? {
        guardFaction.map { ReferenceKey(resolved: $0.id) }
    }

    public init(
        plugins: [(name: String, file: ESMFile)], names: RecordNameLookup = .none
    ) {
        self.init(index: RecordIndex(
            plugins: plugins,
            recordTypes: RecordIndex.referenceRecordTypes
        ), names: names)
    }

    public func faction(_ id: ResolvedFormID) -> ResolvedFaction? {
        table.value(id)
    }

    func faction(editorID: String) -> ResolvedFaction? {
        table.value(editorID: editorID)
    }

    /// The faction one runtime identity names. A separate index, because
    /// `ReferenceKey` lowercases the plugin name and `ResolvedFormID` does not.
    public func faction(key: ReferenceKey) -> ResolvedFaction? {
        factionsByKey[key]
    }

    public func resolvedID(_ id: FormID, fromPlugin pluginName: String) -> ResolvedFormID? {
        index.resolvedID(id, fromPlugin: pluginName)
    }

    /// The raw FormID `pluginName` writes for `key`: the inverse of `resolvedID`.
    public func localFormID(of key: ReferenceKey, inPlugin pluginName: String) -> FormID? {
        guard case let .plugin(name, objectID) = key else { return nil }
        return index.resolver(ofPlugin: pluginName)?
            .localFormID(of: ResolvedFormID(plugin: name, objectID: objectID))
    }

    /// One of `faction`'s own links, such as `JOUT`, in the load-order FormID space
    /// that inventories use.
    public func linkFormID(_ link: FormID?, of faction: ResolvedFaction) -> FormID? {
        guard let link, let id = resolvedID(link, fromPlugin: faction.sourcePlugin) else {
            return nil
        }
        return index.resolver(ofPlugin: FormIDResolver.loadOrderSpaceName)?.localFormID(of: id)
    }

    /// One of `faction`'s own links, such as `STOL` or `JAIL`, as a runtime
    /// identity, resolved through the plugin that defined the faction.
    public func linkKey(_ link: FormID?, of faction: ResolvedFaction) -> ReferenceKey? {
        guard let link, let id = resolvedID(link, fromPlugin: faction.sourcePlugin) else {
            return nil
        }
        return ReferenceKey(resolved: id)
    }

    public func resolve(_ id: FormID, fromPlugin pluginName: String) -> ResolvedFaction? {
        guard let resolved = resolvedID(id, fromPlugin: pluginName) else { return nil }
        return faction(resolved)
    }

    /// A faction link as text: its name when the load order carries the record,
    /// and an explicit unresolved marker when it does not, so a missing record
    /// never reads as a name.
    func displayString(for id: FormID, fromPlugin pluginName: String) -> String {
        resolve(id, fromPlugin: pluginName)?.displayName ?? "[UNRESOLVED] \(id)"
    }

    /// The relations one faction declares, each joined to the record it names.
    /// A relation may name a RACE rather than a FACT, so an unresolved entry is
    /// normal rather than a fault.
    public func relations(of resolved: ResolvedFaction) -> [(
        relation: Faction.Relation,
        faction: ResolvedFaction?
    )] {
        resolved.faction.relations.map {
            ($0, resolve($0.faction, fromPlugin: resolved.sourcePlugin))
        }
    }

    /// The same join without the chain walk, for a caller that already resolved
    /// the memberships it wants named.
    public func memberships(
        _ memberships: [ActorBase.FactionMembership],
        fromPlugin sourcePlugin: String
    ) -> [ResolvedFactionMembership] {
        memberships.map {
            ResolvedFactionMembership(
                rawFaction: $0.faction,
                faction: resolve($0.faction, fromPlugin: sourcePlugin),
                rank: $0.rank
            )
        }
    }

    /// The rank title one membership shows, or nil when the faction does not
    /// resolve or names no title for that rank.
    func rankTitle(
        of membership: ResolvedFactionMembership,
        female: Bool
    ) -> LString? {
        guard let faction = membership.faction, membership.rank >= 0 else { return nil }
        return faction.faction.rankTitle(UInt32(membership.rank), female: female)
    }
}

nonisolated enum FactionStoreLoader: Sendable {
    static func load(root: GameDataRoot, baseFile: ESMFile? = nil) -> FactionStore {
        FactionStore(plugins: ActivePluginFiles.load(root: root, baseFile: baseFile))
    }
}
