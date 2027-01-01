// The references a location lists by location ref type (`LCRT`), which a quest alias
// of the "location alias reference" kind fills from. See docs/skyrim/formats/locations.md.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM

/// What a reference that a plugin after the master files holds does to the list of the
/// location its `XLRL` names, once it is in memory
/// (docs/skyrim/quests/alias-fills.md#location-alias-reference).
nonisolated public struct SpecialReferenceChange: Equatable, Sendable {
    public let reference: ReferenceKey
    public let location: ResolvedFormID
    /// Its present ref types, none for a deleted reference.
    public let types: Set<ReferenceKey>
    /// Whether a master file holds the reference too. The entry it has is then replaced.
    public let replacesEntry: Bool
    public let isPersistent: Bool

    public init(
        reference: ReferenceKey, location: ResolvedFormID, types: Set<ReferenceKey>,
        replacesEntry: Bool, isPersistent: Bool
    ) {
        self.reference = reference
        self.location = location
        self.types = types
        self.replacesEntry = replacesEntry
        self.isPersistent = isPersistent
    }
}

nonisolated extension LocationStore {
    /// The same list after `changes`, of references in memory. One that no master file
    /// holds is added without a search for its old entry, so it can be listed twice.
    public func specialReferences(
        ofType type: ReferenceKey, in locationID: ResolvedFormID,
        changes: [SpecialReferenceChange]
    ) -> [ReferenceKey] {
        let listed = specialReferences(ofType: type, in: locationID)
        let here = changes.filter { sameIdentity($0.location, locationID) }
        guard !here.isEmpty else { return listed }
        let replaced = Set(here.filter(\.replacesEntry).map(\.reference))
        return listed.filter { !replaced.contains($0) }
            + here.filter { $0.types.contains(type) }.map(\.reference)
    }

    /// The references `locationID` lists under `type`, in file order: `LCSR`, then
    /// `ACSR`, without the ones `RCSR` removes.
    public func specialReferences(
        ofType type: ReferenceKey, in locationID: ResolvedFormID
    ) -> [ReferenceKey] {
        guard let resolved = location(locationID) else { return [] }
        let key = { (raw: FormID) in
            resolvedID(raw, fromPlugin: resolved.sourcePlugin).map(ReferenceKey.init(resolved:))
        }
        let place = resolved.location
        let removed = Set(place.removedSpecialReferences.compactMap(key))
        return (place.specialReferences + place.addedSpecialReferences)
            .filter { key($0.type) == type }
            .compactMap { key($0.reference) }
            .filter { !removed.contains($0) }
    }
}

nonisolated extension LocationStore {
    /// Every listed reference with its ref types, without the ones `RCSR` removes.
    static func referenceTypes(
        in locations: some Sequence<ResolvedLocation>,
        index: RecordIndex
    ) -> [ReferenceKey: Set<ReferenceKey>] {
        var types: [ReferenceKey: Set<ReferenceKey>] = [:]
        for resolved in locations {
            let key = { (raw: FormID) in
                index.resolvedID(raw, fromPlugin: resolved.sourcePlugin)
                    .map(ReferenceKey.init(resolved:))
            }
            let place = resolved.location
            let removed = Set(place.removedSpecialReferences.compactMap(key))
            for special in place.specialReferences + place.addedSpecialReferences {
                guard
                    let reference = key(special.reference), !removed.contains(reference),
                    let type = key(special.type)
                else { continue }
                types[reference.namingPlayer, default: []].insert(type)
            }
        }
        return types
    }

    static func worldspaceZoneLocations(
        index: RecordIndex
    ) -> [ResolvedFormID: ResolvedFormID] {
        let zones = ResolvedRecordTable<ResolvedFormID?>(
            index: index,
            types: ["ECZN"],
            decode: { try EncounterZone(record: $0.record) },
            editorID: \.editorID,
            resolve: { _, zone, plugin in
                zone.location.flatMap { index.resolvedID($0, fromPlugin: plugin) }
            }
        ).values.compactMapValues(\.self)
        return ResolvedRecordTable<ResolvedFormID?>(
            index: index,
            types: ["WRLD"],
            decode: { try Worldspace(record: $0.record, localized: $0.localized) },
            editorID: \.editorID,
            resolve: { _, world, plugin in
                world.encounterZone.flatMap { index.resolvedID($0, fromPlugin: plugin) }
                    .flatMap { zones[$0] }
            }
        ).values.compactMapValues(\.self)
    }

    static func worldspaceLocations(index: RecordIndex) -> [ResolvedFormID: ResolvedFormID] {
        ResolvedRecordTable<ResolvedFormID?>(
            index: index,
            types: ["WRLD"],
            decode: { try Worldspace(record: $0.record, localized: $0.localized) },
            editorID: \.editorID,
            resolve: { _, world, plugin in
                world.details.location.flatMap { index.resolvedID($0, fromPlugin: plugin) }
            }
        ).values.compactMapValues(\.self)
    }
}
