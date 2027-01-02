import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState
import simd
import Synchronization

nonisolated public struct PlacedRecordLookup: Sendable {
    let index: LoadOrderRecordIndex
    private let templates: ActorTemplateResolver?
    /// Every worldspace by its editor ID in lower case, decoded once.
    let worldspacesByName: FirstUseValue<[String: Worldspace]>

    private let holders = HolderFacts()

    var resolver: FormIDResolver {
        index.space
    }

    public init(index: LoadOrderRecordIndex, templates: ActorTemplateResolver? = nil) {
        self.index = index
        self.templates = templates
        worldspacesByName = FirstUseValue { LoadOrderMaps(index: index).worldspacesByName() }
    }

    /// The winning record behind `key`, or nil for a key of a plugin outside the
    /// load order, a deleted record, or one that is not a REFR or ACHR.
    public func entry(for key: ReferenceKey) -> RuntimeReferenceEntry? {
        guard
            case let .plugin(name, objectID) = key,
            let formID = resolver.localFormID(
                of: ResolvedFormID(plugin: name, objectID: objectID)
            ),
            let found = index.record(withFormID: formID), !found.record.isDeleted
        else { return nil }
        let decoded: RuntimeReferenceRecord? = switch found.record.type {
        case "REFR": attempt { try found.decode(PlacedReference.init(record:)) }
            .map { .reference($0) }
        case "ACHR": attempt { try found.decode(PlacedActor.init(record:)) }.map { .actor($0) }
        default: nil
        }
        guard let decoded else { return nil }
        return RuntimeReferenceEntry(
            key: key,
            formID: formID,
            isPersistent: found.record.flags.contains(.persistent),
            record: decoded,
            baseScripts: baseScripts(of: decoded)
        )
    }

    /// The entries of `keys` with a script of their own or of their base. The player's own
    /// reference is left out, because it goes by another key.
    public func scriptedEntries(of keys: [ReferenceKey]) -> [RuntimeReferenceEntry] {
        keys.filter { $0 != .playerReference }.compactMap(entry(for:))
            .filter { !$0.scripts.isEmpty }
    }

    private func baseScripts(of record: RuntimeReferenceRecord) -> [AttachedScript] {
        if case let .actor(actor) = record {
            return attempt { try templates?.resolveScripts(base: actor.base).value } ?? []
        }
        guard
            case let .reference(reference) = record,
            let base = index.record(withFormID: reference.base)
        else { return [] }
        return attempt { try base.decode { try RecordFields.scripts(of: $0) } } ?? []
    }

    /// The VMAD scripts of the base record behind `key`, such as a book's or an armour's.
    /// Empty for a key outside the load order or a type that carries no scripts.
    public func scripts(ofBase key: ReferenceKey) -> [AttachedScript] {
        guard
            case let .plugin(name, objectID) = key,
            let formID = resolver.localFormID(of: ResolvedFormID(plugin: name, objectID: objectID))
        else { return [] }
        return scripts(ofBase: formID)
    }

    /// The same for a FormID of the load order.
    public func scripts(ofBase formID: FormID) -> [AttachedScript] {
        guard let found = index.record(withFormID: formID), !found.record.isDeleted
        else { return [] }
        return attempt { try found.decode { try RecordFields.scripts(of: $0) } } ?? []
    }

    /// The mesh key of the reference's base model, such as
    /// `meshes\\furniture\\prisonercarriage\\prisonercarriage01.nif`.
    public func baseModelPath(for key: ReferenceKey) -> String? {
        guard
            let base = entry(for: key)?.placedReference?.base,
            let found = index.record(withFormID: base)
        else { return nil }
        let path: String? = if found.record.type == "STAT" {
            attempt { try found.decode(StaticObject.init(record:)) }?.modelPath
        } else if ModelBase.supportedTypes.contains(found.record.type) {
            attempt { try found.decode { try ModelBase(record: $0, localized: found.localized) } }?
                .modelPath
        } else {
            nil
        }
        guard
            let path,
            let normalized = attempt({ try VirtualFileSystem.normalize(path) })
        else { return nil }
        return normalized.hasPrefix("meshes\\") ? normalized : "meshes\\" + normalized
    }

    /// The radius in the `LIGH` record `base`; nil for any other record.
    public func lightRadius(ofBase base: FormID) -> Float? {
        guard
            let found = index.record(withFormID: base), found.record.type == "LIGH"
        else { return nil }
        return attempt {
            try found.decode { try LightRecord(record: $0, localized: found.localized) }
        }.map { Float($0.radius) }
    }

    /// The positions along the unkeyed linked references from `start`, which is the
    /// path a patrol walks. Stops at a loop, a missing link, or `limit` points.
    public func linkedChain(from start: ReferenceKey, limit: Int = 64) -> [SIMD3<Float>] {
        linkedKeys(from: start, limit: limit).compactMap { key in
            entry(for: key).flatMap {
                $0.placedReference?.placement.position ?? $0.placedActor?.placement.position
            }
        }
    }

    /// The Sky Markers of that path.
    public func linkedSkyMarkers(from start: ReferenceKey, limit: Int = 64) -> [SkyMarker] {
        linkedKeys(from: start, limit: limit).compactMap { key in
            guard let marker = entry(for: key)?.placedReference, marker.isSkyMarker
            else { return nil }
            return SkyMarker(
                point: marker.placement.position,
                yaw: Float.pi / 2 - marker.placement.rotation.z
            )
        }
    }

    /// `XMarkerHeading` of `Skyrim.esm`.
    private static let headingMarker = FormID(0x34)

    /// What the markers of that path ask of the walk to them. An idle marker's own radius
    /// does not count.
    public func linkedPatrolMarkers(
        from start: ReferenceKey, limit: Int = 64
    ) -> [PatrolMarker] {
        let keys = linkedKeys(from: start, limit: limit)
        var markers = keys.compactMap { key -> PatrolMarker? in
            guard let marker = entry(for: key)?.placedReference else { return nil }
            let isIdleMarker = recordType(ofBase: marker.base) == "IDLM"
            var patrolMarker = PatrolMarker(
                point: marker.placement.position,
                radius: isIdleMarker ? 0 : marker.lightRadius ?? 0,
                asksFacing: isIdleMarker || marker.base == Self.headingMarker
            )
            patrolMarker.heading = marker.placement.rotation.z
            return patrolMarker
        }
        if
            let last = keys.last, let next = link(from: last), keys.contains(next),
            let end = markers.indices.last
        {
            markers[end].leadsBackTo = entry(for: next)?
                .placedReference?.placement.position
        }
        return markers
    }

    /// The unkeyed linked reference of `key`.
    private func link(from key: ReferenceKey) -> ReferenceKey? {
        let entry = entry(for: key)
        let links = entry?.placedReference?.linkedReferences
            ?? entry?.placedActor?.details.linkedReferences ?? []
        return links.first { $0.keyword == nil }
            .flatMap { ReferenceKey.resolve($0.ref, using: resolver) }
    }

    /// The references of that path.
    public func linkedKeys(from start: ReferenceKey, limit: Int = 64) -> [ReferenceKey] {
        var keys: [ReferenceKey] = []
        var visited: Set<ReferenceKey> = []
        var next: ReferenceKey? = start
        while
            let key = next, keys.count < limit, visited.insert(key).inserted,
            entry(for: key) != nil
        {
            keys.append(key)
            next = link(from: key)
        }
        return keys
    }

    /// The `ACTI KNAM` keyword an actor needs before the activator's trigger sees it.
    /// Nil when the reference's base is no activator or names no keyword.
    public func activatorKeyword(for key: ReferenceKey) -> FormID? {
        guard
            let base = entry(for: key)?.placedReference?.base,
            let found = index.record(withFormID: base), found.record.type == "ACTI"
        else { return nil }
        return attempt { try found.decode { try ModelBase(record: $0, localized: found.localized) }
        }?
            .interactionKeyword
    }

    /// The record type of the base object `base`, such as `STAT` or `DOOR`.
    public func recordType(ofBase base: FormID) -> FourCC? {
        index.record(withFormID: base)?.record.type
    }

    /// Where a player arriving through the load door `door` stands: the arrival that the
    /// door's partner stores, since each side of a load door holds the other side's arrival.
    public func arrival(through door: PlacedReference) -> PlacedReference.Placement? {
        guard
            let partner = door.teleportDestination?.door,
            let found = index.record(withFormID: partner), !found.record.isDeleted,
            let placed = attempt({ try found.decode(PlacedReference.init(record:)) })
        else { return nil }
        return placed.teleportDestination?.placement
    }

    /// Where the CELL `formID` sits, loaded or not: its grid square or its interior.
    public func location(ofCell formID: FormID) -> CellSceneLocation? {
        guard
            let found = index.record(withFormID: formID), found.record.type == "CELL",
            let cell = attempt({ try Cell(record: found.record, localized: found.localized) })
        else { return nil }
        if cell.isInterior {
            return .interior(formID)
        }
        return cell.grid.map { .exterior(CellCoordinate(x: $0.x, y: $0.y)) }
    }

    /// The editor ID of the WRLD whose cells hold `formID`; nil for an interior record.
    public func worldspaceEditorID(holding formID: FormID) -> String? {
        guard let world = index.worldFormID(containing: formID) else { return nil }
        return holders.worldspaceEditorID(of: world) {
            guard let found = index.record(withFormID: world), found.record.type == "WRLD"
            else { return nil }
            return attempt {
                try Worldspace(record: found.record, localized: found.localized)
            }?.editorID
        }
    }

    /// The CELL whose children hold `formID`, an exterior one's persistent cell included.
    public func cellFormID(holding formID: FormID) -> FormID? {
        index.cellFormID(containing: formID)
    }

    /// The WRLD whose cells hold `formID`; nil for an interior record.
    public func worldFormID(holding formID: FormID) -> FormID? {
        index.worldFormID(containing: formID)
    }

    /// The interior CELL whose children hold `formID`; nil for an exterior one.
    public func interiorCell(holding formID: FormID) -> FormID? {
        guard let cellID = index.cellFormID(containing: formID) else { return nil }
        let isInterior = holders.isInterior(cellID) {
            guard let found = index.record(withFormID: cellID), found.record.type == "CELL"
            else { return false }
            return attempt { try Cell(record: found.record, localized: found.localized) }?
                .isInterior == true
        }
        return isInterior ? cellID : nil
    }
}

/// What the worldspaces and cells asked so far are, because thousands of references share
/// one, and reading its record again costs more than reading the reference.
nonisolated private final class HolderFacts: Sendable {
    private let editorIDs = Mutex<[FormID: String?]>([:])
    private let interiors = Mutex<[FormID: Bool]>([:])

    func worldspaceEditorID(of world: FormID, read: () -> String?) -> String? {
        if let known = editorIDs.withLock({ $0[world] }) { return known }
        let editorID = read()
        editorIDs.withLock { $0[world] = .some(editorID) }
        return editorID
    }

    func isInterior(_ cell: FormID, read: () -> Bool) -> Bool {
        if let known = interiors.withLock({ $0[cell] }) { return known }
        let isInterior = read()
        interiors.withLock { $0[cell] = isInterior }
        return isInterior
    }
}

extension PlacedRecordLookup {
    /// The maps built from every plugin of the load order: navmesh routes and worldspaces.
    nonisolated struct LoadOrderMaps {
        let index: LoadOrderRecordIndex
    }
}
