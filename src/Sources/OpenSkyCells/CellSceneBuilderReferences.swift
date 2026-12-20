// Reference collection and runtime-index assembly. Persistent and temporary
// placements render alike, so collection flattens them, but the runtime index
// needs to know which group each came from (UESP "Mod File Format" — Groups).

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldState

/// A decoded REFR plus the children group it was stored in.
nonisolated public struct CollectedReference: Sendable {
    public let reference: PlacedReference
    public let isPersistent: Bool
}

/// A decoded ACHR plus the children group it was stored in.
nonisolated public struct CollectedActor: Sendable {
    public let actor: PlacedActor
    public let isPersistent: Bool
    /// The generated key of an actor the running game created; nil for an ACHR.
    var spawnKey: ReferenceKey?
}

nonisolated extension CellSceneBuilder.CellReferenceBuilder {
    /// Live REFRs of every plugin from the persistent and temporary children
    /// groups, tagged with their group. Other record types are not static
    /// placements and are not counted (docs/skyrim/world/cell-scene.md). A REFR that
    /// fails to decode is counted as malformed.
    nonisolated func collectTaggedReferences(
        in cell: FoundCell?,
        counts: inout BuildCounts
    ) -> [CollectedReference] {
        guard let cell else { return [] }
        let base = collectBaseReferences(in: cell.children, counts: &counts)
        return owner.recordIndex.mergingLaterReferences(
            base,
            cell: FormID(cell.formID),
            counts: &counts
        )
    }

    nonisolated private func collectBaseReferences(
        in cellChildren: ESMGroup?,
        counts: inout BuildCounts
    ) -> [CollectedReference] {
        guard
            let cellChildren,
            let children = owner.records.childrenOrSkip(cellChildren) else { return [] }
        var refs: [CollectedReference] = []
        for case let .group(group) in children {
            guard
                group.kind == .cellPersistentChildren || group.kind == .cellTemporaryChildren,
                let records = owner.records.childrenOrSkip(group)
            else { continue }
            let isPersistent = group.kind == .cellPersistentChildren
            for case let .record(record) in records where record.type == "REFR" {
                guard !record.isDeleted else { continue }
                counts.totalRefs += 1
                do {
                    try refs.append(CollectedReference(
                        reference: PlacedReference(record: record), isPersistent: isPersistent
                    ))
                } catch {
                    counts.malformedRefs += 1
                    let id = FormID(record.formID).description
                    CellSceneBuilder.logger
                        .warning("malformed REFR \(id, privacy: .public) skipped")
                }
            }
        }
        return refs
    }

    /// Untagged collection for the render and collision paths, which place
    /// persistent and temporary records identically.
    nonisolated func collectReferences(
        in cell: FoundCell?,
        counts: inout BuildCounts
    ) -> [PlacedReference] {
        collectTaggedReferences(in: cell, counts: &counts).map(\.reference)
    }

    /// Index entries for the references a finished cell placed. A reference from
    /// a local temporary group is temporary; everything else, including refs
    /// merged from the worldspace persistent CELL, is persistent.
    nonisolated func referenceEntries(
        refs: [PlacedReference],
        collected: [CollectedReference]
    ) -> [RuntimeReferenceEntry] {
        let temporaryIDs = Set(
            collected.lazy.filter { !$0.isPersistent }.map(\.reference.formID)
        )
        return refs.compactMap { ref in
            runtimeEntry(
                formID: ref.formID,
                isPersistent: !temporaryIDs.contains(ref.formID),
                record: .reference(ref)
            )
        }
    }

    nonisolated func actorEntries(
        _ collected: [CollectedActor], deltas: [ReferenceKey: ReferenceStateDelta] = [:]
    ) -> [RuntimeReferenceEntry] {
        collected.compactMap { entry in
            if let key = entry.spawnKey {
                return RuntimeReferenceEntry(
                    key: key, formID: entry.actor.formID, isPersistent: true,
                    record: .actor(entry.actor),
                    baseScripts: baseScripts(of: .actor(entry.actor), key: key, deltas: deltas)
                )
            }
            return runtimeEntry(
                formID: entry.actor.formID,
                isPersistent: entry.isPersistent,
                record: .actor(entry.actor),
                deltas: deltas
            )
        }
    }

    /// Nil when the FormID is null or otherwise unresolvable against the
    /// plugin's master list: an unkeyed record has no runtime identity, so it
    /// is left out of the index rather than given a placeholder key.
    nonisolated func runtimeEntry(
        formID: FormID,
        isPersistent: Bool,
        record: RuntimeReferenceRecord,
        deltas: [ReferenceKey: ReferenceStateDelta] = [:]
    ) -> RuntimeReferenceEntry? {
        guard let key = ReferenceKey.resolve(formID, using: owner.formIDResolver) else {
            return nil
        }
        return RuntimeReferenceEntry(
            key: key, formID: formID, isPersistent: isPersistent, record: record,
            baseScripts: baseScripts(of: record, key: key, deltas: deltas)
        )
    }

    /// A placed actor's roll, at the player level `deltas` froze for it.
    nonisolated func leveledRoll(
        of key: ReferenceKey, base: FormID, deltas: [ReferenceKey: ReferenceStateDelta]
    ) -> LeveledRoll {
        CellSceneBuilder.CellBaseScripts(owner: owner)
            .leveledRoll(of: key, base: base, deltas: deltas)
    }

    nonisolated private func baseScripts(
        of record: RuntimeReferenceRecord, key: ReferenceKey,
        deltas: [ReferenceKey: ReferenceStateDelta]
    ) -> [AttachedScript] {
        CellSceneBuilder.CellBaseScripts(owner: owner)
            .scripts(of: record, key: key, deltas: deltas)
    }
}

extension CellSceneBuilder.CellBaseScripts {
    /// A placed actor's roll, at the player level `deltas` froze for it.
    nonisolated func leveledRoll(
        of key: ReferenceKey, base: FormID, deltas: [ReferenceKey: ReferenceStateDelta]
    ) -> LeveledRoll {
        owner.leveling.roll(
            for: key, base: base, cell: nil,
            frozenLevel: deltas[key]?.component(LeveledRollState.self)?.playerLevel
        )
    }

    nonisolated func scripts(
        of record: RuntimeReferenceRecord, key: ReferenceKey,
        deltas: [ReferenceKey: ReferenceStateDelta]
    ) -> [AttachedScript] {
        switch record {
        case let .reference(reference):
            let base = reference.base.rawValue
            return owner.modelIndex.modelBaseIndexBuildingIfNeeded()[base]?.scriptData.scripts
                ?? owner.modelIndex.otherBaseScriptsBuildingIfNeeded()[base] ?? []
        case let .actor(actor):
            let templates = owner.actorBuilder.resolver.actorResolversBuildingIfNeeded().template
                .rolling(leveledRoll(of: key, base: actor.base, deltas: deltas))
            return attempt { try templates.resolveScripts(base: actor.base).value } ?? []
        case .projectile:
            // No vanilla `HAZD` or `PROJ` has a script, and neither is a scripted base type.
            return []
        }
    }
}

nonisolated extension CellSceneBuilder {
    var referenceBuilder: CellSceneBuilder.CellReferenceBuilder {
        CellSceneBuilder.CellReferenceBuilder(owner: self)
    }
}
