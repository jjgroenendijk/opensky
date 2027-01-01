// Load-order-wide LCTN/LCRT lookup and parent traversal above RecordIndex.
// Raw links are resolved relative to the definition that carries them; a
// visited set bounds malformed parent cycles without imposing an arbitrary
// depth limit.

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM

nonisolated public struct ResolvedLocation: Equatable, Sendable {
    public let id: ResolvedFormID
    public let location: Location
    public let sourcePlugin: String
}

nonisolated public struct LocationStore: Sendable {
    private let index: RecordIndex
    private let keywordStore: KeywordStore
    private let table: ResolvedRecordTable<ResolvedLocation>
    /// Each unique NPC base's placed reference, from the `LCUN` and `ACUN` lists. The last
    /// location that names an actor wins. A base the lists miss, such as `Ralof`,
    /// falls back to its one persistent placed actor.
    public let uniqueActorReferences: [ReferenceKey: ReferenceKey]
    /// Each NPC base's one persistent placed actor, which is always in memory.
    public let persistentActorReferences: [ReferenceKey: ReferenceKey]
    /// Each base's first entry in the `LCUN` and `ACUN` lists in data order, without the
    /// actors that `RCUN` takes out.
    public let listedUniqueActorReferences: [ReferenceKey: ReferenceKey]
    /// The same entries as stand-in records, one per reference.
    public let listedUniqueActors: [ListedUniqueActor]
    /// Every location in data order.
    public let orderedLocations: [ResolvedFormID]
    /// Each unique actor reference's editor location, from the same lists
    /// (docs/skyrim/formats/locations.md#editor-location).
    public let editorLocations: [ReferenceKey: ResolvedFormID]
    /// The location ref types each reference is listed under, over every location.
    private let referenceTypes: [ReferenceKey: Set<ReferenceKey>]
    /// The `DOBJ` `LRTB` ref type, which marks a location's bosses.
    public let bossType: ReferenceKey?
    /// The locations that list each reference under `bossType`.
    let bossLocations: [ReferenceKey: [ResolvedFormID]]
    /// `DOBJ` `KWDO`: a location with this keyword plays the cleared music.
    public let clearableKeyword: ResolvedFormID?

    /// What the `LCID`, `ACID`, `LCEP`, and `ACEP` lists say about references, which
    /// answers "disabled" for a reference that is not loaded.
    public let listedEnableStates: LocationEnableLists

    public var locations: [ResolvedFormID: ResolvedLocation] {
        table.values
    }

    public var skippedRecords: SkippedRecords {
        table.skipped
    }

    /// Every persistent placed reference of the load order, loaded or not, which an
    /// alias search outside the loaded area reads.
    public let persistentPlacements: [PersistentPlacement]
    /// Each worldspace's own `XLCN` location (docs/skyrim/formats/locations.md#cell-link).
    public let worldspaceLocations: [ResolvedFormID: ResolvedFormID]
    /// The location of each worldspace's encounter zone.
    public let worldspaceZoneLocations: [ResolvedFormID: ResolvedFormID]
    /// The cells an alias search walks in each worldspace.
    public let worldspaceCellRanges: WorldspaceCellRanges

    public init(index: RecordIndex, persistentPlacements: [PersistentPlacement] = []) {
        self.index = index
        self.persistentPlacements = persistentPlacements
        persistentActorReferences = PersistentActorIndex
            .singleReferences(in: persistentPlacements)
        keywordStore = KeywordStore(index: index)
        table = ResolvedRecordTable(
            index: index,
            types: ["LCTN"],
            decode: { try Location(record: $0.record, localized: $0.localized) },
            editorID: \.editorID,
            resolve: { ResolvedLocation(id: $0, location: $1, sourcePlugin: $2) }
        )
        let listed = Self.uniqueActors(in: table.values.values, index: index)
        uniqueActorReferences = persistentActorReferences
            .merging(listed.references) { _, listed in listed }
        let known = table
        let ordered = index.orderedRecordIDs(of: ["LCTN"]).filter { known.value($0) != nil }
        orderedLocations = ordered
        let entries = ListedUniqueActor.all(in: ordered.compactMap(known.value), index: index)
        listedUniqueActors = entries
        listedUniqueActorReferences = Dictionary(
            entries.map { ($0.base, $0.reference) }, uniquingKeysWith: { first, _ in first }
        )
        editorLocations = listed.locations
        referenceTypes = Self.referenceTypes(in: table.values.values, index: index)
        listedEnableStates = LocationEnableLists(locations: table.values.values, index: index)
        let defaults = DefaultObjectStore(index: index)
        bossType = defaults.object(tag: "LRTB").map(ReferenceKey.init(resolved:))
        clearableKeyword = defaults.object(tag: "KWDO")
        bossLocations = Self.locations(
            listing: bossType, in: table.values.values, index: index
        )
        worldspaceLocations = Self.worldspaceLocations(index: index)
        worldspaceZoneLocations = Self.worldspaceZoneLocations(index: index)
        worldspaceCellRanges = WorldspaceCellRanges(index: index)
    }

    /// The ref types `reference` is listed under in any location's `LCSR` or `ACSR`.
    public func specialReferenceTypes(of reference: ReferenceKey) -> Set<ReferenceKey> {
        referenceTypes[reference] ?? []
    }

    /// `ACUN` adds to the master's `LCUN`; the shipped masters keep most actors in `ACUN`.
    private static func uniqueActors(
        in locations: some Sequence<ResolvedLocation>,
        index: RecordIndex
    ) -> (references: [ReferenceKey: ReferenceKey], locations: [ReferenceKey: ResolvedFormID]) {
        var references: [ReferenceKey: ReferenceKey] = [:]
        var places: [ReferenceKey: ResolvedFormID] = [:]
        for location in locations.sorted(by: { $0.id.description < $1.id.description }) {
            let plugin = location.sourcePlugin
            for actor in location.location.uniqueActors + location.location.addedUniqueActors {
                guard
                    let base = index.resolvedID(actor.actorBase, fromPlugin: plugin),
                    let reference = index.resolvedID(actor.actorReference, fromPlugin: plugin)
                else { continue }
                let key = ReferenceKey(resolved: reference)
                references[ReferenceKey(resolved: base)] = key
                places[key] = index.resolvedID(actor.location, fromPlugin: plugin)
            }
        }
        return (references, places)
    }

    public init(plugins: [(name: String, file: ESMFile)]) {
        let index = RecordIndex(plugins: plugins, recordTypes: RecordIndex.referenceRecordTypes)
        self.init(
            index: index,
            persistentPlacements: PersistentActorIndex.placements(plugins: plugins, index: index)
        )
    }

    /// The KYWD records over the same index, for conditions that name a keyword.
    public var keywords: KeywordStore {
        keywordStore
    }

    public func location(_ id: ResolvedFormID) -> ResolvedLocation? {
        table.value(id)
    }

    func location(editorID: String) -> ResolvedLocation? {
        table.value(editorID: editorID)
    }

    public func resolvedID(_ id: FormID, fromPlugin pluginName: String) -> ResolvedFormID? {
        index.resolvedID(id, fromPlugin: pluginName)
    }

    public func resolve(_ id: FormID, fromPlugin pluginName: String) -> ResolvedLocation? {
        guard let resolved = resolvedID(id, fromPlugin: pluginName) else { return nil }
        return location(resolved)
    }

    /// True when `candidate` is `ancestor` or reaches it through PNAM.
    public func isWithin(_ candidate: ResolvedFormID, ancestor: ResolvedFormID) -> Bool {
        var current: ResolvedFormID? = candidate
        var visited: Set<ResolvedFormID> = []
        while let id = current, visited.insert(id).inserted {
            if sameIdentity(id, ancestor) {
                return true
            }
            current = parentID(of: id)
        }
        return false
    }

    /// Location keywords are queried over the PNAM chain. Vanilla data uses
    /// parent-only keywords on child places; the same visited-set rule as
    /// `isWithin` makes malformed cycles terminate.
    public func hasKeyword(_ keyword: ResolvedFormID, in locationID: ResolvedFormID) -> Bool {
        var current: ResolvedFormID? = locationID
        var visited: Set<ResolvedFormID> = []
        while
            let id = current,
            visited.insert(id).inserted,
            let resolved = location(id)
        {
            if
                resolved.location.keywords.keywords.contains(where: { raw in
                    resolvedID(raw, fromPlugin: resolved.sourcePlugin).map {
                        sameIdentity($0, keyword)
                    } ?? false
                })
            {
                return true
            }
            current = parentID(of: id)
        }
        return false
    }

    func hasKeyword(editorID: String, in locationID: ResolvedFormID) -> Bool {
        guard let keyword = keywordStore.keyword(editorID: editorID)?.id else { return false }
        return hasKeyword(keyword, in: locationID)
    }

    /// Resolves a KYWD parameter and proves the target record exists.
    public func keyword(_ id: FormID, fromPlugin pluginName: String) -> ResolvedFormID? {
        guard let resolved = resolvedID(id, fromPlugin: pluginName) else { return nil }
        return keywordStore.keyword(resolved)?.id
    }

    /// True when both locations are the same at the immediate level, or reach
    /// the same nearest ancestor carrying `keyword`.
    public func sharesLocation(
        _ left: ResolvedFormID,
        _ right: ResolvedFormID,
        at keyword: ResolvedFormID?
    ) -> Bool? {
        guard location(left) != nil, location(right) != nil else { return nil }
        guard let keyword else { return sameIdentity(left, right) }
        guard keywordStore.keyword(keyword) != nil else { return nil }
        guard
            let leftAncestor = firstAncestor(of: left, carrying: keyword),
            let rightAncestor = firstAncestor(of: right, carrying: keyword)
        else { return false }
        return sameIdentity(leftAncestor, rightAncestor)
    }

    /// True when `candidate` or one of its parents is a location leaf in the
    /// already-flattened form list.
    public func isWithinAny(
        _ candidate: ResolvedFormID,
        locations entries: [ResolvedFormID?]
    ) -> Bool? {
        guard location(candidate) != nil else { return nil }
        return entries.compactMap(\.self).contains { isWithin(candidate, ancestor: $0) }
    }

    /// Resolves CELL XLCN through the same load order as LCTN.
    public func location(
        containing cell: Cell,
        fromPlugin pluginName: String
    ) -> ResolvedLocation? {
        guard let raw = cell.location else { return nil }
        return resolve(raw, fromPlugin: pluginName)
    }

    /// The location's own `NAM1` music type, in the load-order FormID space.
    /// Parents are not read: vanilla repeats a parent's `NAM1` on its child.
    public func musicType(of locationID: ResolvedFormID) -> FormID? {
        guard
            let resolved = location(locationID),
            let raw = resolved.location.music,
            let music = resolvedID(raw, fromPlugin: resolved.sourcePlugin),
            let space = index.resolver(ofPlugin: FormIDResolver.loadOrderSpaceName)
        else { return nil }
        return space.localFormID(of: music)
    }

    /// The selected location followed by its parents. A malformed cycle is
    /// represented once and then terminates, matching the containment queries.
    public func parentChain(of locationID: ResolvedFormID) -> [ResolvedLocation] {
        var chain: [ResolvedLocation] = []
        var current: ResolvedFormID? = locationID
        var visited: Set<ResolvedFormID> = []
        while
            let id = current,
            visited.insert(id).inserted,
            let resolved = location(id)
        {
            chain.append(resolved)
            current = parentID(of: id)
        }
        return chain
    }

    /// Whether the two `PNAM` chains share a parent above both locations. With a keyword,
    /// the shared parent must carry it.
    public func hasCommonParent(
        _ left: ResolvedFormID, _ right: ResolvedFormID, carrying keyword: ResolvedFormID?
    ) -> Bool {
        let rightParents = parentChain(of: right).dropFirst()
        return parentChain(of: left).dropFirst().contains { parent in
            rightParents.contains { sameIdentity($0.id, parent.id) }
                && keyword.map { hasKeyword($0, in: parent.id) } ?? true
        }
    }

    private func parentID(of id: ResolvedFormID) -> ResolvedFormID? {
        guard
            let resolved = location(id),
            let parent = resolved.location.parent
        else { return nil }
        return resolvedID(parent, fromPlugin: resolved.sourcePlugin)
    }

    /// `locationID` or its nearest parent that carries `keyword` itself.
    public func nearestLocation(
        from locationID: ResolvedFormID, carrying keyword: ResolvedFormID
    ) -> ResolvedFormID? {
        firstAncestor(of: locationID, carrying: keyword)
    }

    private func firstAncestor(
        of locationID: ResolvedFormID,
        carrying keyword: ResolvedFormID
    ) -> ResolvedFormID? {
        var current: ResolvedFormID? = locationID
        var visited: Set<ResolvedFormID> = []
        while let id = current, visited.insert(id).inserted {
            guard let resolved = location(id) else { return nil }
            let matches = resolved.location.keywords.keywords.contains { raw in
                resolvedID(raw, fromPlugin: resolved.sourcePlugin).map {
                    sameIdentity($0, keyword)
                } ?? false
            }
            if matches {
                return id
            }
            current = parentID(of: id)
        }
        return nil
    }

    func sameIdentity(_ left: ResolvedFormID, _ right: ResolvedFormID) -> Bool {
        left.objectID == right.objectID
            && left.plugin.caseInsensitiveCompare(right.plugin) == .orderedSame
    }
}

nonisolated enum LocationStoreLoader: Sendable {
    static func load(root: GameDataRoot, baseFile: ESMFile? = nil) -> LocationStore {
        LocationStore(plugins: ActivePluginFiles.load(root: root, baseFile: baseFile))
    }
}
