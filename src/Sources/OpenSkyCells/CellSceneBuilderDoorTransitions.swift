// Door transitions and the exterior doors and persistent references of a worldspace.

import Foundation
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyTerrain
public import OpenSkyWorldInterface
public import OpenSkyWorldState

nonisolated public struct DoorTransition: Sendable {
    public let sourceDoor: FormID
    public let destinationDoor: FormID
    public let destinationPlacement: PlacedReference.Placement
    public let scene: CellScene
    /// The worldspace of an exterior destination; nil for an interior.
    public var worldspaceEditorID: String?
    /// The links a random door made on this use, both ways; empty for any other use.
    public var newDoorLinks: [(key: ReferenceKey, link: ReferenceDoorLink)] = []
    /// What a random door's base remembers of this use; nil when it did not search.
    public var randomDoorSearch: RandomDoorSearch?
}

nonisolated extension CellSceneBuilder.CellDoorTransitionBuilder {
    nonisolated private static func placedReference(
        _ found: LoadOrderRecord
    ) throws -> PlacedReference {
        do {
            return try found.decode(PlacedReference.init(record:))
        } catch {
            throw CellSceneError.malformedRecord(
                type: found.record.type,
                formID: found.formID,
                reason: String(describing: error)
            )
        }
    }

    /// Lightweight door probe over WRLD persistent refs. Their storage is the
    /// persistent CELL; physical REFR position supplies streamed-cell ownership.
    nonisolated public func exteriorDoors(
        worldspaceEditorID: String
    ) throws -> [(coordinate: CellCoordinate, door: PlacedDoor)] {
        let localized = owner.file.isLocalized
        let world = try owner.records.worldChildrenGroup(
            editorID: worldspaceEditorID, localized: localized
        )
        return persistentReferences(in: world, localized: localized)
            .filter { $0.teleportDestination != nil }
            .flatMap { ref -> [(coordinate: CellCoordinate, door: PlacedDoor)] in
                let doors = owner.assembler.interactions.resolveDoors(refs: [ref])
                let coordinate = CellGridManager.cellCoordinate(for: ref.placement.position)
                return doors.map { (coordinate, $0) }
            }
    }

    /// Merges local refs with the persistent CELL refs whose position lies in
    /// `coordinate`. Local teleport doors are filtered by position too.
    nonisolated public func exteriorReferences(
        local: [PlacedReference],
        world: FoundWorld,
        coordinate: CellCoordinate,
        localized: Bool
    ) -> [PlacedReference] {
        var byID: [FormID: PlacedReference] = [:]
        for ref in local where exteriorReference(ref, belongsTo: coordinate) {
            byID[ref.formID] = ref
        }
        for ref in persistentReferences(in: world, localized: localized)
            where CellGridManager.cellCoordinate(for: ref.placement.position) == coordinate
        {
            byID[ref.formID] = ref
        }
        return byID.values.sorted { $0.formID.rawValue < $1.formID.rawValue }
    }

    nonisolated private func exteriorReference(
        _ reference: PlacedReference,
        belongsTo coordinate: CellCoordinate
    ) -> Bool {
        guard reference.teleportDestination != nil else { return true }
        return CellGridManager.cellCoordinate(for: reference.placement.position) == coordinate
    }

    /// The worldspace's persistent references and actors by FormID, where an exterior
    /// `XESP` parent usually lives. Built once per worldspace.
    nonisolated func persistentParentPool(
        in world: FoundWorld,
        localized: Bool
    ) -> EnableParentPool {
        ParentPool(host: self).persistentParentPool(in: world, localized: localized)
    }

    nonisolated func persistentReferences(
        in world: FoundWorld,
        localized: Bool
    ) -> [PlacedReference] {
        let key = world.formID.rawValue
        if let cached = owner.caches.exteriorPersistentRefs[key] {
            return cached
        }
        var counts = BuildCounts()
        let refs = owner.recordIndex.persistentCell(in: world, localized: localized).map {
            owner.referenceBuilder.collectReferences(in: $0, counts: &counts)
        } ?? []
        owner.caches.exteriorPersistentRefs[key] = refs
        return refs
    }

    /// Source REFR XTEL -> destination door REFR -> owning CELL, then builds it.
    /// An exterior destination builds in the worldspace that holds the door, and
    /// `worldspaceEditorID` is only the fallback for a door outside any WRLD group.
    /// A door REFR that fails to decode throws `CellSceneError.malformedRecord`.
    nonisolated public func buildDoorTransition(
        from sourceDoor: FormID,
        worldspaceEditorID: String,
        state: WorldStateSnapshot = .empty
    ) throws -> DoorTransition {
        let index = owner.recordIndex.loadOrderIndexBuildingIfNeeded()
        if let cell = index.record(withFormID: sourceDoor), cell.record.type == "CELL" {
            return try buildInteriorEntry(cell: sourceDoor, state: state)
        }
        guard
            let sourceRecord = index.record(withFormID: sourceDoor),
            sourceRecord.record.type == "REFR", !sourceRecord.record.isDeleted
        else {
            throw CellSceneError.doorReferenceNotFound(formID: sourceDoor)
        }
        let source = try Self.placedReference(sourceRecord)
        guard let teleport = source.teleportDestination else {
            let target = try RandomDoors(host: self, owner: owner)
                .randomDoorTarget(source: source, index: index, state: state)
            var transition = try buildTransition(
                from: sourceDoor,
                to: (target.door, target.arrival),
                worldspaceEditorID: worldspaceEditorID,
                state: state
            )
            transition.newDoorLinks = target.links
            transition.randomDoorSearch = target.search
            return transition
        }
        let destinationID = teleport.door
        guard
            let destinationRecord = index.record(withFormID: destinationID),
            destinationRecord.record.type == "REFR", !destinationRecord.record.isDeleted
        else {
            throw CellSceneError.teleportDestinationNotFound(formID: destinationID)
        }
        let destination = try Self.placedReference(destinationRecord)
        guard index.record(withFormID: destination.base)?.record.type == "DOOR" else {
            throw CellSceneError.teleportDestinationNotFound(formID: destinationID)
        }
        return try buildTransition(
            from: sourceDoor,
            to: (destination, teleport.placement),
            worldspaceEditorID: worldspaceEditorID,
            state: state
        )
    }

    /// An interior with no door leading in, such as `LabyrinthianMaze`, entered as the
    /// console's `coc` does (`CenterOnCellMarker`); a cell with no reference is entered at
    /// its origin.
    nonisolated private func buildInteriorEntry(
        cell: FormID,
        state: WorldStateSnapshot
    ) throws -> DoorTransition {
        let scene = try owner.interiorBuilder.buildInteriorScene(cellFormID: cell, state: state)
        let placed = scene.references.sortedEntries().compactMap(\.placedReference)
        let arrival = CenterOnCellMarker.placement(in: placed)
            ?? PlacedReference.Placement(position: .zero, rotation: .zero)
        return DoorTransition(
            sourceDoor: cell,
            destinationDoor: cell,
            destinationPlacement: arrival,
            scene: scene
        )
    }

    /// Builds the cell that holds the target door, with the player at its arrival.
    nonisolated private func buildTransition(
        from sourceDoor: FormID,
        to target: (door: PlacedReference, arrival: PlacedReference.Placement),
        worldspaceEditorID: String,
        state: WorldStateSnapshot
    ) throws -> DoorTransition {
        let index = owner.recordIndex.loadOrderIndexBuildingIfNeeded()
        let (destination, authoredArrival) = target
        var arrival = authoredArrival
        let destinationID = destination.formID

        let scene: CellScene
        var worldspace: String?
        if
            let interior = owner.referenceBuilder.states.placedRecords
                .interiorCell(holding: destinationID)
        {
            scene = try owner.interiorBuilder.buildInteriorScene(cellFormID: interior, state: state)
        } else {
            let world = worldspaceName(holding: destinationID, in: index)
                ?? worldspaceEditorID
            let grid = CellGridManager.cellCoordinate(for: destination.placement.position)
            scene = try owner.buildScene(
                worldspaceEditorID: world,
                gridX: grid.x,
                gridY: grid.y,
                state: state
            )
            worldspace = world
            arrival = PlacedReference.Placement(
                position: Worldspace.clamped(arrival.position, centre: scene.fixedAreaCentre),
                rotation: arrival.rotation
            )
        }
        return DoorTransition(
            sourceDoor: sourceDoor,
            destinationDoor: destinationID,
            destinationPlacement: arrival,
            scene: scene,
            worldspaceEditorID: worldspace
        )
    }

    /// The editor ID of the WRLD whose world children hold `formID`.
    nonisolated func worldspaceName(
        holding formID: FormID,
        in index: LoadOrderRecordIndex
    ) -> String? {
        index.worldFormID(containing: formID)
            .flatMap { owner.waterBuilder.worldspaceIndexBuildingIfNeeded()[$0.rawValue]?.editorID }
    }
}

extension CellSceneBuilder.CellDoorTransitionBuilder {
    /// Finds the persistent parent of a door's target.
    nonisolated struct ParentPool {
        let host: CellSceneBuilder.CellDoorTransitionBuilder

        func persistentParentPool(
            in world: FoundWorld,
            localized: Bool
        ) -> EnableParentPool {
            let owner = host.owner
            let key = world.formID.rawValue
            if let cached = owner.caches.exteriorPersistentPools[key] {
                return cached
            }
            let pool = owner.loadPhases.measure(.cellLookup) {
                var pool = EnableParentPool()
                for ref in host.persistentReferences(in: world, localized: localized) {
                    pool.references[ref.formID] = ref
                }
                for actor in owner.actorBuilder.persistentActors(in: world, localized: localized) {
                    pool.actors[actor.formID] = actor
                }
                return pool
            }
            owner.caches.exteriorPersistentPools[key] = pool
            return pool
        }
    }
}
