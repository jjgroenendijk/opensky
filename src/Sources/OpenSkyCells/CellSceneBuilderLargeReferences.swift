// Large references and Is Full LOD references past the loaded grid: the distant LOD ring
// draws them with their full model, in their enable state (docs/skyrim/world/distant-lod.md).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
public import OpenSkyRendering
import OpenSkyTerrain
import OpenSkyWorldState

/// References the distant ring draws with their full model, and the object IDs whose
/// enable change must rebuild the ring: each candidate and its enable parent.
nonisolated public struct DistantReferences: Sendable {
    public var placements: [RenderPlacement] = []
    public var watchedObjectIDs: Set<UInt32> = []

    mutating func watch(_ references: [PlacedReference]) {
        for reference in references {
            watchedObjectIDs.insert(reference.formID.objectID)
            if let parent = reference.enableParent?.parent {
                watchedObjectIDs.insert(parent.objectID)
            }
        }
    }
}

nonisolated extension CellSceneBuilder.CellLargeReferenceBuilder {
    /// The ring's large references, placed as their cells place them, in the enable state
    /// `state` and their enable parents give, as in their own cells.
    nonisolated func largeReferencePlacements(
        worldspaceEditorID: String,
        cells: Set<CellCoordinate>,
        state: WorldStateSnapshot = .empty
    ) -> DistantReferences {
        let listed = largeReferences(worldspaceEditorID: worldspaceEditorID, cells: cells)
        let filter = LargeReferenceFilter(
            statics: owner.modelIndex.statIndexBuildingIfNeeded(), caches: owner.caches,
            loadOrder: owner.recordIndex.loadOrderIndexBuildingIfNeeded().loadOrder
        )
        return cellReferencePlacements(
            worldspaceEditorID: worldspaceEditorID, cells: Set(listed.keys), state: state
        ) { cell, collected in filter.kept(listed[cell] ?? [], of: collected) }
    }

    /// The references `pick` names in each of `cells`, read from their cell and put in the
    /// enable state their own cell would give them.
    nonisolated private func cellReferencePlacements(
        worldspaceEditorID: String,
        cells: Set<CellCoordinate>,
        state: WorldStateSnapshot,
        pick: (CellCoordinate, [CollectedReference]) -> Set<UInt32>
    ) -> DistantReferences {
        var counts = BuildCounts()
        var references: [PlacedReference] = []
        var result = DistantReferences()
        let deltas = state.deltasByKey()
        for cell in cells.sorted(by: { ($0.x, $0.y) < ($1.x, $1.y) }) {
            guard
                let source = attempt({
                    try owner.modelIndex.exteriorBuildSource(
                        worldspaceEditorID: worldspaceEditorID, gridX: cell.x, gridY: cell.y
                    )
                })
            else { continue }
            let collected = owner.referenceBuilder.collectTaggedReferences(
                in: source.cell,
                counts: &counts
            )
            let wanted = pick(cell, collected)
            guard !wanted.isEmpty else { continue }
            let placed = owner.doorTransitions.exteriorReferences(
                local: collected.map(\.reference), world: source.world,
                coordinate: cell, localized: owner.pluginLocalized
            ).filter { wanted.contains($0.formID.rawValue) }
            result.watch(placed)
            references += owner.referenceBuilder.states.applyRuntimeState(
                refs: placed,
                entries: owner.referenceBuilder.referenceEntries(
                    refs: placed,
                    collected: collected
                ),
                deltas: deltas,
                parentPool: owner.doorTransitions.persistentParentPool(
                    in: source.world,
                    localized: owner.pluginLocalized
                ),
                counts: &counts
            )
        }
        result.placements = placements(of: references, counts: &counts)
        return result
    }

    /// The temporary Is Full LOD references in the worldspace's cells outside `loadedCells`.
    /// The first walk finds the cells that hold one; later builds read only those cells.
    nonisolated func temporaryFullLODPlacements(
        worldspaceEditorID: String,
        loadedCells: Set<CellCoordinate>,
        state: WorldStateSnapshot = .empty
    ) -> DistantReferences {
        guard
            let world = attempt({
                try owner.records.worldChildrenGroup(
                    editorID: worldspaceEditorID, localized: owner.pluginLocalized
                )
            })
        else { return DistantReferences() }
        let cells = temporaryFullLODCells(in: world).subtracting(loadedCells)
        let lights = owner.interiorLighting.lightIndexBuildingIfNeeded()
        return cellReferencePlacements(
            worldspaceEditorID: worldspaceEditorID, cells: cells, state: state
        ) { _, collected in
            Set(
                collected.lazy.filter {
                    !$0.isPersistent && $0.reference.isFullLOD
                        && lights[$0.reference.base.rawValue] == nil
                }
                .map(\.reference.formID.rawValue)
            )
        }
    }

    /// The cells where any plugin stores a live temporary REFR with the Is Full LOD flag.
    /// Only the record header is read, so the walk decodes no reference. A cell kept here
    /// whose flag a later plugin clears draws nothing: the placements read the merged cell.
    nonisolated func temporaryFullLODCells(in world: FoundWorld) -> Set<CellCoordinate> {
        let key = world.formID.rawValue
        if let cached = owner.caches.temporaryFullLODCellIndex[key] {
            return cached
        }
        let scan = CellSceneBuilder.TemporaryFullLODScan(
            records: owner.records,
            loadOrder: owner.recordIndex.loadOrderIndexBuildingIfNeeded()
        )
        var found: Set<CellCoordinate> = []
        for (grid, cell) in owner.recordIndex.exteriorCells(
            in: world,
            localized: owner.pluginLocalized
        ) where scan.holdsTemporaryFullLOD(cell) {
            found.insert(CellCoordinate(x: grid.x, y: grid.y))
        }
        owner.caches.temporaryFullLODCellIndex[key] = found
        return found
    }

    /// The worldspace's persistent Is Full LOD references outside `loadedCells`, in their
    /// enable state. The loaded cells draw their own.
    nonisolated func fullLODPlacements(
        worldspaceEditorID: String,
        loadedCells: Set<CellCoordinate>,
        state: WorldStateSnapshot = .empty
    ) -> DistantReferences {
        var result = DistantReferences()
        guard
            let world = attempt({
                try owner.records.worldChildrenGroup(
                    editorID: worldspaceEditorID, localized: owner.pluginLocalized
                )
            })
        else { return result }
        // The flag gives a light no distant range (docs/skyrim/rendering/object-fade.md).
        let lights = owner.interiorLighting.lightIndexBuildingIfNeeded()
        let wanted = owner.doorTransitions.persistentReferences(
            in: world,
            localized: owner.pluginLocalized
        ).filter {
            $0.isFullLOD && lights[$0.base.rawValue] == nil
                && !loadedCells.contains(CellGridManager.cellCoordinate(for: $0.placement.position))
        }
        guard !wanted.isEmpty else { return result }
        result.watch(wanted)
        var counts = BuildCounts()
        let entries = wanted.compactMap {
            owner.referenceBuilder.runtimeEntry(
                formID: $0.formID,
                isPersistent: true,
                record: .reference($0)
            )
        }
        let enabled = owner.referenceBuilder.states.applyRuntimeState(
            refs: wanted, entries: entries, deltas: state.deltasByKey(),
            parentPool: owner.doorTransitions.persistentParentPool(
                in: world,
                localized: owner.pluginLocalized
            ),
            counts: &counts
        )
        result.placements = placements(of: enabled, counts: &counts)
        return result
    }

    nonisolated private func placements(
        of references: [PlacedReference], counts: inout BuildCounts
    ) -> [RenderPlacement] {
        owner.records.instances.resolveInstances(refs: references, counts: &counts)
            .filter { !$0.model.meshes.isEmpty }
            .map { instance in
                var placement = RenderPlacement(
                    model: instance.model,
                    transform: instance.transform,
                    bounds: owner.meshes.bounds(
                        forPath: instance.modelPath,
                        surface: instance.surface
                    )?
                        .transformed(by: instance.transform)
                )
                placement.emittance = instance.emittance
                placement.fadeCategory = instance.fadeCategory
                return placement
            }
    }

    /// `RNAM` FormIDs by the cell each reference sits in, kept to `cells`.
    nonisolated private func largeReferences(
        worldspaceEditorID: String,
        cells: Set<CellCoordinate>
    ) -> [CellCoordinate: Set<UInt32>] {
        guard
            !cells.isEmpty,
            let world = owner.waterBuilder.worldspaceIndexBuildingIfNeeded().values
                .first(where: { $0.editorID == worldspaceEditorID })
        else { return [:] }
        return largeReferenceIndex(world: world.formID.rawValue).filter { cells.contains($0.key) }
    }

    /// Each plugin's `WRLD` lists only the large references it adds, so the lists of
    /// every plugin are joined, as `RNAM` counts on the install show.
    nonisolated private func largeReferenceIndex(world: UInt32) -> [CellCoordinate: Set<UInt32>] {
        if let cached = owner.caches.largeReferenceIndex[world] {
            return cached
        }
        var skipped = SkippedRecords()
        let versions = owner.recordIndex.loadOrderIndexBuildingIfNeeded().loadOrder
            .decodeEveryVersion(
                of: "WRLD",
                skipped: &skipped,
                using: WorldspaceLargeReferenceCell.decodeAll(record:)
            )
        var index: [CellCoordinate: Set<UInt32>] = [:]
        for entry in (versions[world] ?? []).flatMap(\.largeReferences) {
            for reference in entry.references {
                let cell = CellCoordinate(x: Int32(reference.cell.x), y: Int32(reference.cell.y))
                index[cell, default: []].insert(reference.reference.rawValue)
            }
        }
        owner.caches.largeReferenceIndex[world] = index
        return index
    }
}
