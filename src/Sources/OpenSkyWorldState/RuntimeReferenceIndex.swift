// The decoded REFR/ACHR records of one built cell, keyed by `ReferenceKey`.
// Built once on the build queue and immutable, so it crosses to the main thread in
// `CellScene` without a lock. State that outlives the cell lives in a store above.

import Foundation
public import OpenSkyFormatsESM

/// The decoded record a runtime reference stands for. REFR and ACHR are the
/// two placement records a cell build retains; both are plain value types.
nonisolated public enum RuntimeReferenceRecord: Sendable {
    case reference(PlacedReference)
    case actor(PlacedActor)
    /// A `PHZD` placed hazard or a `PGRE` placed trap rune.
    case projectile(PlacedProjectile)
}

/// One indexed placement: its stable key, the raw FormID it was placed under,
/// whether the cell stored it persistently, and the decoded record. The fields sit in
/// one shared object, so a lookup copies a reference, not the whole record.
nonisolated public struct RuntimeReferenceEntry: Sendable {
    private final class Storage: Sendable {
        let key: ReferenceKey
        let formID: FormID
        let isPersistent: Bool
        let record: RuntimeReferenceRecord
        let baseScripts: [AttachedScript]

        init(
            key: ReferenceKey, formID: FormID, isPersistent: Bool,
            record: RuntimeReferenceRecord, baseScripts: [AttachedScript]
        ) {
            self.key = key
            self.formID = formID
            self.isPersistent = isPersistent
            self.record = record
            self.baseScripts = baseScripts
        }
    }

    private let storage: Storage

    /// Session-stable identity, resolved through the plugin's master list.
    public var key: ReferenceKey {
        storage.key
    }

    /// Load-order-relative FormID exactly as the plugin spelled it. Retained
    /// because collision raycasts and interaction metadata address references
    /// by raw FormID, so both lookup directions must work.
    public var formID: FormID {
        storage.formID
    }

    /// True when the record came from a cell persistent children group or from
    /// the worldspace persistent CELL. Persistent references outlive the
    /// streaming lifetime of the cell they are rendered in.
    public var isPersistent: Bool {
        storage.isPersistent
    }

    public var record: RuntimeReferenceRecord {
        _read { yield storage.record }
    }

    /// `VMAD` scripts of the base object, which the reference runs too.
    public var baseScripts: [AttachedScript] {
        storage.baseScripts
    }

    /// The scripts this reference runs: its own over its base object's.
    public var scripts: [AttachedScript] {
        let own = placedReference?.scriptData.scripts ?? placedActor?.scriptData.scripts
            ?? placedProjectile?.scriptData.scripts ?? []
        return own.overlaying(base: baseScripts)
    }

    public var placedReference: PlacedReference? {
        guard case let .reference(reference) = record else { return nil }
        return reference
    }

    public var placedActor: PlacedActor? {
        guard case let .actor(actor) = record else { return nil }
        return actor
    }

    public var placedProjectile: PlacedProjectile? {
        guard case let .projectile(projectile) = record else { return nil }
        return projectile
    }

    public init(
        key: ReferenceKey,
        formID: FormID,
        isPersistent: Bool,
        record: RuntimeReferenceRecord,
        baseScripts: [AttachedScript] = []
    ) {
        storage = Storage(
            key: key, formID: formID, isPersistent: isPersistent,
            record: record, baseScripts: baseScripts
        )
    }
}

/// Immutable per-cell lookup by `ReferenceKey` and by FormID. The last duplicate wins,
/// as in the exterior reference merge.
nonisolated public struct RuntimeReferenceIndex: Sendable {
    private var entriesByKey: [ReferenceKey: RuntimeReferenceEntry]
    private var keysByFormID: [FormID: ReferenceKey]
    /// Present ACHR entries in `sortedKeys()` order, built once: per-frame actor
    /// systems read this list, and the index never changes after a build. A
    /// disabled actor stays findable by key but is not in this list.
    public let sortedActorEntries: [RuntimeReferenceEntry]
    /// The object IDs some entry names as its `XESP` enable parent, built once so a
    /// script's enable or disable checks a cell without reading every record.
    public let enableParentObjectIDs: Set<UInt32>
    /// The entries placed as map markers, in `sortedKeys()` order.
    public let mapMarkerKeys: [ReferenceKey]
    /// Sorted once: the index never changes, and many readers walk it in order.
    private let orderedKeys: [ReferenceKey]
    /// Finds a reference that no entry holds, such as one in a cell that is not loaded.
    private var elsewhere: (@MainActor @Sendable (ReferenceKey) -> RuntimeReferenceEntry?)?

    /// Cells built without reference retention (synthetic render tests) use
    /// this rather than an optional field.
    public static let empty = RuntimeReferenceIndex(entries: [])

    public init(entries: [RuntimeReferenceEntry], absentActors: Set<ReferenceKey> = []) {
        var byKey: [ReferenceKey: RuntimeReferenceEntry] = [:]
        var byFormID: [FormID: ReferenceKey] = [:]
        byKey.reserveCapacity(entries.count)
        byFormID.reserveCapacity(entries.count)
        for entry in entries {
            byKey[entry.key] = entry
            byFormID[entry.formID] = entry.key
        }
        entriesByKey = byKey
        keysByFormID = byFormID
        sortedActorEntries = byKey.values
            .filter { $0.placedActor != nil && !absentActors.contains($0.key) }
            .sorted { $0.key < $1.key }
        enableParentObjectIDs = Set(byKey.values.compactMap { $0.enableParent?.parent.objectID })
        orderedKeys = byKey.keys.sorted()
        mapMarkerKeys = orderedKeys.filter { byKey[$0]?.placedReference?.mapMarker != nil }
    }

    public var count: Int {
        entriesByKey.count
    }

    var isEmpty: Bool {
        entriesByKey.isEmpty
    }

    public subscript(key: ReferenceKey) -> RuntimeReferenceEntry? {
        if let entry = entriesByKey[key] {
            return entry
        }
        guard let elsewhere else { return nil }
        return MainActor.assumeIsolated { elsewhere(key) }
    }

    /// The same entries, with a lookup by key that goes on in `find`. The lists and the
    /// lookup by FormID keep to the entries. Only for an index read on the main actor.
    public func lookingElsewhere(
        _ find: @escaping @MainActor @Sendable (ReferenceKey) -> RuntimeReferenceEntry?
    ) -> RuntimeReferenceIndex {
        var index = self
        index.elsewhere = find
        return index
    }

    public func entry(for formID: FormID) -> RuntimeReferenceEntry? {
        guard let key = keysByFormID[formID] else { return nil }
        return entriesByKey[key]
    }

    /// Keys in `ReferenceKey`'s total order. Dictionary iteration order is
    /// nondeterministic, so every caller that walks the whole index — save
    /// serialization and inspection UI among them — walks it through here.
    public func sortedKeys() -> [ReferenceKey] {
        orderedKeys
    }

    /// Entries in `sortedKeys()` order.
    public func sortedEntries() -> [RuntimeReferenceEntry] {
        orderedKeys.compactMap { entriesByKey[$0] }
    }
}
