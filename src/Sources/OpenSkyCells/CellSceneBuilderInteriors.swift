// Interior cell build and door destination lookup. Block labels under the CELL
// top group are hints only, so the walk also tries siblings. Sources: UESP
// https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/CELL and /REFR; xEdit
// UpdateInteriorCellGroup in
// https://github.com/TES5Edit/TES5Edit/blob/dev-4.1.6/Core/wbImplementation.pas

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRendering
import OpenSkyTerrain
import OpenSkyWorldInterface
public import OpenSkyWorldState

nonisolated extension CellSceneBuilder.CellInteriorBuilder {
    /// - Parameter state: runtime changes, applied as in the exterior build.
    nonisolated public func buildInteriorScene(
        cellFormID: FormID,
        state: WorldStateSnapshot = .empty
    ) throws -> CellScene {
        owner.assembler.resetTouchedAssets()
        let localized = owner.file.isLocalized
        guard let found = findInteriorCell(formID: cellFormID, localized: localized) else {
            throw CellSceneError.interiorCellNotFound(formID: cellFormID)
        }
        var counts = BuildCounts()
        let collected = owner.referenceBuilder.collectTaggedReferences(in: found, counts: &counts)
        let location = CellSceneLocation.interior(cellFormID)
        let resolved = owner.referenceBuilder.states.effectiveReferences(
            (collected.map(\.reference), collected), state: state, location: location,
            counts: &counts
        )
        let collision = owner.collisionBuilder.triggers
            .buildCollision(resolved: resolved, location: location)
        let volumes = owner.waterVolumeBuilder.interiorVolumes(resolved.references, found: found)
        let effective = owner.interiorLighting.puttingOutLights(in: resolved, water: volumes)
        let instances = owner.records.instances.resolveInstances(
            refs: effective, cellOwner: found.cell.owner, counts: &counts
        )
        let entries = owner.referenceBuilder.states.entriesByFormID(resolved.entries)
        let actors = owner.actorBuilder.buildInteriorActors(
            cell: found, location: location, localized: localized,
            deltas: resolved.deltas, collision: collision.staticCollision,
            parents: ActorEnableParents(references: entries)
        )
        let lighting = owner.interiorLighting
            .buildInteriorLighting(cell: found.cell, references: effective)
        let skyMode = CellSkyMode.interior(
            found.cell.flags, in: worldSky(of: state.lastOutdoorWorldspace)
        )
        let hazards = owner.objectBuilder.hazards.collectHazards(in: found, resolved: resolved)
        var scene = owner.assembler.makeScene(
            cell: (found, (x: 0, y: 0)),
            instances: instances,
            geometry: CellGeometryBuild(
                location: location,
                doors: owner.assembler.interactions.resolveDoors(refs: effective),
                interactions: owner.assembler.interactions.resolveInteractions(refs: effective),
                terrain: nil, grass: nil,
                water: owner.waterBuilder.buildInteriorWater(found: found, instances: instances),
                sky: skyMode == .none ? nil : SkyParameters(),
                lighting: skyMode == .full ? nil : lighting?.lighting,
                pointLights: lighting?.pointLights ?? [],
                skyMode: skyMode, staticCollision: collision.staticCollision,
                triggerVolumes: collision.triggerVolumes,
                dynamicBodies: collision.dynamicBodies,
                navmeshes: owner.referenceBuilder.collectNavmeshes(in: found),
                actors: actors,
                referenceEntries: resolved.entries + hazards.entries,
                stateSequence: state.sequence,
                vehicleFollowers: resolved.vehicleFollowers,
                fadingReferences: resolved.fadingReferences,
                rooms: owner.interiorLighting.rooms(references: effective)
            ),
            counts: counts
        )
        scene.localMapHidePlanes = owner.assembler.interactions.localMapHidePlanes(refs: effective)
        scene.waterVolumes = volumes
        return owner.objectBuilder.hazards
            .finished(scene, hazards: hazards.hazards, collision: collision)
    }
}

nonisolated extension CellSceneBuilder.CellInteriorBuilder {
    /// The part of a worldspace in the sky mode, not that of its parent.
    private func worldSky(of editorID: String?) -> CellSkyMode.WorldSky {
        let world = editorID.flatMap { name in
            owner.waterBuilder.worldspaceIndexBuildingIfNeeded().values.first {
                $0.editorID?.caseInsensitiveCompare(name) == .orderedSame
            }
        }
        return world.map(CellSkyMode.WorldSky.init(of:)) ?? CellSkyMode.WorldSky()
    }

    /// Groups whose labels match the object ID's ones and tens digits run first.
    /// The rest still run, because UESP warns labels may be stale.
    nonisolated func findInteriorCell(
        formID: FormID,
        localized: Bool
    ) -> FoundCell? {
        let block = Int32(formID.objectID % 10)
        let subBlock = Int32((formID.objectID / 10) % 10)
        let base = owner.file.topGroup(of: "CELL").flatMap { top in
            findInteriorCell(
                in: top,
                formID: formID.rawValue,
                expected: (block, subBlock),
                localized: localized
            )
        }
        guard
            let found = owner.recordIndex.loadOrderCell(formID: formID, base: base),
            found.cell.isInterior
        else { return nil }
        return found
    }

    nonisolated private func findInteriorCell(
        in group: ESMGroup,
        formID: UInt32,
        expected: (block: Int32, subBlock: Int32),
        localized: Bool
    ) -> FoundCell? {
        guard let children = owner.records.childrenOrSkip(group) else { return nil }
        for (index, child) in children.enumerated() {
            guard
                case let .record(record) = child, record.type == "CELL",
                record.formID == formID,
                let cell = owner.records.decodeOrSkip(record, using: {
                    try Cell(record: $0, localized: localized)
                }),
                cell.isInterior
            else { continue }
            return FoundCell(
                cell: cell,
                formID: record.formID,
                children: owner.records.cellChildrenGroup(
                    following: index, in: children, cellFormID: record.formID
                )
            )
        }

        let groups = children.compactMap { child -> ESMGroup? in
            guard case let .group(group) = child else { return nil }
            let accepted = group.kind == .interiorCellBlock
                || group.kind == .interiorCellSubBlock
            return accepted ? group : nil
        }
        let prioritized = groups.sorted { lhs, rhs in
            let lhsMatch = interiorLabelMatches(
                lhs, block: expected.block, subBlock: expected.subBlock
            )
            let rhsMatch = interiorLabelMatches(
                rhs, block: expected.block, subBlock: expected.subBlock
            )
            return lhsMatch && !rhsMatch
        }
        for child in prioritized {
            let found = findInteriorCell(
                in: child,
                formID: formID,
                expected: expected,
                localized: localized
            )
            if let found {
                return found
            }
        }
        return nil
    }

    nonisolated private func interiorLabelMatches(
        _ group: ESMGroup,
        block: Int32,
        subBlock: Int32
    ) -> Bool {
        switch group.kind {
        case .interiorCellBlock: group.blockNumber == block
        case .interiorCellSubBlock: group.blockNumber == subBlock
        default: false
        }
    }
}

nonisolated extension CellSceneBuilder {
    public var interiorBuilder: CellSceneBuilder.CellInteriorBuilder {
        CellSceneBuilder.CellInteriorBuilder(owner: self)
    }

    var interiorLighting: CellSceneBuilder.CellInteriorLighting {
        CellSceneBuilder.CellInteriorLighting(owner: self)
    }

    public var doorTransitions: CellSceneBuilder.CellDoorTransitionBuilder {
        CellSceneBuilder.CellDoorTransitionBuilder(owner: self)
    }
}
