// Routes each collision shape into its partition or dynamic body.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRendering
import OpenSkyWorldState
import simd

nonisolated extension CellSceneBuilder.CellCollisionRouter {
    /// Loads one placement's collision model and routes its solid bodies to the
    /// dynamic world or to the immutable shape list.
    nonisolated func route(
        placement: CellCollisionPlacement,
        library: NIFCollisionLibrary,
        materialTypes: MaterialTypeIndex,
        into accumulator: inout CellCollisionAccumulator
    ) {
        guard
            let model = loadCollisionModel(
                placement, library: library, stats: &accumulator.stats
            ) else { return }
        accumulator.record(model: model)
        let solid = model.bodies.enumerated().filter(\.element.isPlayerSolid)
        let modelKey = library.canonicalKey(
            for: placement.modelPath, ammunition: placement.ammunition
        )
        // Only the *simulated* bodies leave the immutable set. A model routinely
        // mixes the two — a shelf whose plank is fixed and whose contents are
        // not — and the real-data probe measured the cost of getting this wrong:
        // routing a whole model to the dynamic world because one of its bodies
        // was movable took the shelf away with it, and everything resting on the
        // shelf fell through the world.
        let simulates = Self.simulates(under: placement.motionType)
        let simulated = owner.simulatesDynamicBodies ? solid.filter { simulates($0.element) } : []
        let navigationPieces = movingPieces(simulated, placement: placement, modelKey: modelKey)
        let dynamic = jointedPlacements(
            of: model, placement: placement, materialTypes: materialTypes,
            navigationPieces: navigationPieces
        ) ?? dynamicPlacement(
            bodies: simulated.map(\.element), placement: placement,
            materialTypes: materialTypes, navigationPieces: navigationPieces
        ).map { [$0] } ?? []
        accumulator.dynamicBodies += dynamic.map { placed in
            var placed = placed
            placed.definition.isComplex = model.isComplex
            return placed
        }
        let remaining = dynamic.isEmpty ? solid : solid.filter { !simulates($0.element) }
        let fixed = model.bodies.enumerated().filter { dynamic.isEmpty || !simulates($0.element) }
        if placement.isNavmeshObstacle {
            // A navmesh cut box such as an `L_NAVCUT` body blocks no one, so every fixed
            // body counts here, not only the solid ones.
            accumulator.navigationObstacles += obstaclePieces(
                fixed, placement: placement, modelKey: modelKey
            )
        }
        if placement.isCuttingDoor {
            accumulator.doorPieces += obstaclePieces(
                Array(model.bodies.enumerated()), placement: placement, modelKey: modelKey
            )
        }
        if !placement.isAttached {
            let boxes = fixedBodyBounds(of: model, placement: placement, modelKey: modelKey)
            accumulator.include(fixedBodies: boxes)
        }
        accumulator.trapBodies += Self.trapBodies(among: fixed, of: model, placement: placement)
        for (bodyIndex, body) in remaining {
            let keyframed = Self.keyframedBody(body, of: model, placement: placement)
            for (shapeIndex, shape) in body.shapes.enumerated() {
                place(
                    shape: shape,
                    placement: ShapePlacement(
                        key: CellCollisionPartitionKey(modelKey, bodyIndex, shapeIndex),
                        transform: placement.transform * body.transform * shape.transform,
                        reference: placement.reference,
                        layer: body.collisionLayer,
                        isMeshTree: body.isMeshTree,
                        keyframed: keyframed
                    ),
                    materialTypes: materialTypes,
                    into: &accumulator
                )
            }
        }
    }

    nonisolated private static func trapBodies(
        among fixed: [(offset: Int, element: NIFCollisionBody)], of model: NIFCollisionModel,
        placement: CellCollisionPlacement
    ) -> [CellTrapBody] {
        fixed.filter(\.element.isTrapBody).map { index, body in
            body.trapBody(
                at: index, placement: placement,
                motionNumber: motionNumber(of: body, in: model, placement: placement)
            )
        }
    }

    /// Whether `body` is fixed on this reference. A script can change a body without mass
    /// only to keyframed or fixed.
    nonisolated private static func isFixed(
        _ body: NIFCollisionBody, of model: NIFCollisionModel, placement: CellCollisionPlacement
    ) -> Bool {
        guard body.carrier != .shapePhantom else { return false }
        if placement.hasScriptedMotion {
            if placement.motionType == .fixed { return true }
            guard placement.motionType == .dynamic, !body.dynamics.canBecomeDynamic
            else { return false }
        }
        return body.isFixed || (placement.isStatic && model.hasHavokFlag)
    }

    /// The number a trap tells its scripts for a body the dynamic world does not simulate.
    nonisolated private static func motionNumber(
        of body: NIFCollisionBody, in model: NIFCollisionModel, placement: CellCollisionPlacement
    ) -> Int32 {
        if body.carrier == .shapePhantom { return TrapBody.volumeMotion }
        if placement.isAttached { return Int32(NIFMotionSystem.keyframed.rawValue) }
        if isFixed(body, of: model, placement: placement) {
            return Int32(NIFMotionSystem.fixed.rawValue)
        }
        return simulates(under: placement.motionType)(body)
            ? body.dynamics.movingMotionNumber : Int32(NIFMotionSystem.keyframed.rawValue)
    }

    /// The keyframed state of `body`, or nil when it is fixed or moves freely.
    nonisolated private static func keyframedBody(
        _ body: NIFCollisionBody, of model: NIFCollisionModel, placement: CellCollisionPlacement
    ) -> KeyframedBody? {
        let isFree = !placement.isAttached && simulates(under: placement.motionType)(body)
        guard
            !isFree, body.carrier != .shapePhantom,
            placement.isAttached || !isFixed(body, of: model, placement: placement)
        else { return nil }
        let place = placement.placement
        return KeyframedBody(
            placement: MatrixMath.placement(
                position: place.position, rotation: place.rotation, scale: 1
            ),
            maximumLinearSpeed: body.dynamics.maxLinearVelocity
                * NIFCollisionModel.havokToEngineScale,
            maximumAngularSpeed: body.dynamics.maxAngularVelocity
        )
    }

    /// The world box of each shape on a fixed body, solid or not
    /// (docs/skyrim/ui/local-map.md).
    nonisolated private func fixedBodyBounds(
        of model: NIFCollisionModel, placement: CellCollisionPlacement, modelKey: String
    ) -> [ModelBounds] {
        model.bodies.enumerated().flatMap { bodyIndex, body -> [ModelBounds] in
            guard Self.isFixed(body, of: model, placement: placement) else { return [] }
            return body.shapes.enumerated().flatMap { shapeIndex, shape in
                owner.collisionPartitionCache.partitions(
                    key: CellCollisionPartitionKey(modelKey, bodyIndex, shapeIndex),
                    geometry: shape.geometry, welding: shape.welding
                ).partitions.map {
                    $0.localBounds.transformed(
                        by: placement.transform * body.transform * shape.transform
                    )
                }
            }
        }
    }

    /// Each body on a layer with `COLL` `GNAM` 0x04, with its shapes' bounds in the body's
    /// frame (docs/skyrim/formats/navmesh.md#obstacle-references).
    nonisolated private func obstaclePieces(
        _ bodies: [(offset: Int, element: NIFCollisionBody)], placement: CellCollisionPlacement,
        modelKey: String
    ) -> [NavigationObstaclePiece] {
        let roles = owner.modelIndex.collisionLayerRolesBuildingIfNeeded()
        return bodies.compactMap { bodyIndex, body in
            guard roles.cutsNavmesh(layer: UInt32(body.collisionLayer)) else {
                return nil
            }
            let bounds = body.shapes.enumerated().flatMap { shapeIndex, shape in
                owner.collisionPartitionCache.partitions(
                    key: CellCollisionPartitionKey(modelKey, bodyIndex, shapeIndex),
                    geometry: shape.geometry, welding: shape.welding
                ).partitions.map { $0.localBounds.transformed(by: shape.transform) }
            }
            guard let first = bounds.first else { return nil }
            let union = bounds.dropFirst().reduce(first) { whole, part in
                ModelBounds(min: simd_min(whole.min, part.min), max: simd_max(whole.max, part.max))
            }
            return NavigationObstaclePiece(
                reference: placement.reference, bounds: union,
                transform: placement.transform * body.transform, block: body.targetBlock
            )
        }
    }

    /// Moves `pieces` from the world into the reference's frame, keeping its scale, so a
    /// loose body can carry them.
    nonisolated private func movingPieces(
        _ bodies: [(offset: Int, element: NIFCollisionBody)], placement: CellCollisionPlacement,
        modelKey: String
    ) -> [NavigationObstaclePiece] {
        guard placement.isNavmeshObstacle else { return [] }
        return localPieces(
            obstaclePieces(bodies, placement: placement, modelKey: modelKey), placement: placement
        )
    }

    nonisolated private func localPieces(
        _ pieces: [NavigationObstaclePiece], placement: CellCollisionPlacement
    ) -> [NavigationObstaclePiece] {
        let toLocal = MatrixMath.scale(uniform: placement.scale) * placement.transform.inverse
        return pieces.map { piece in
            var local = piece
            local.transform = toLocal * piece.transform
            return local
        }
    }

    /// Which bodies simulate: the model's own choice, every body with a movable mass after
    /// `SetMotionType(Motion_Dynamic)`, or none after the two that hold.
    nonisolated static func simulates(
        under motionType: ReferenceMotionType?
    ) -> (NIFCollisionBody) -> Bool {
        switch motionType {
        case nil: { $0.dynamics.isSimulated }
        case .dynamic: { $0.dynamics.canBecomeDynamic }
        case .keyframed, .fixed: { _ in false }
        }
    }

    /// One placed reference's simulated body, or nil where the whole reference stays
    /// static. A model with joints the solver does not know stays static: without them, a
    /// hanging rack would fall out of the world.
    nonisolated private func dynamicPlacement(
        bodies: [NIFCollisionBody],
        placement: CellCollisionPlacement,
        materialTypes: MaterialTypeIndex,
        navigationPieces: [NavigationObstaclePiece]
    ) -> DynamicBodyPlacement? {
        guard
            let key = placement.key,
            bodies.allSatisfy(\.constraints.isEmpty),
            var definition = DynamicBodyDefinition(
                bodies: bodies, referenceScale: placement.scale, materials: materialTypes,
                forcesSimulation: placement.motionType == .dynamic
            )
        else { return nil }
        definition.navigationPieces = navigationPieces
        definition.skipsSettling = placement.skipsSettling
        return DynamicBodyPlacement(
            key: key,
            reference: placement.reference,
            definition: definition,
            originPosition: placement.placement.position,
            orientation: simd_quatf(MatrixMath.placement(
                position: .zero, rotation: placement.placement.rotation, scale: 1
            ))
        )
    }

    /// Places one decoded shape into the cell's shape list: its broadphase
    /// partitions through the cache, its world transform, and the MATT its
    /// Havok material resolves to. One logical shape stays one
    /// stats entry however many broadphase leaves it splits into.
    nonisolated private func place(
        shape: NIFCollisionShape,
        placement: ShapePlacement,
        materialTypes: MaterialTypeIndex,
        into accumulator: inout CellCollisionAccumulator
    ) {
        let partitioning = owner.collisionPartitionCache.partitions(
            key: placement.key,
            geometry: shape.geometry, welding: shape.welding
        )
        accumulator.stats.decodeFailureCount += partitioning.failureCount
        guard !partitioning.partitions.isEmpty else { return }
        let placed = StaticCollisionShape.placed(
            reference: placement.reference,
            transform: placement.transform,
            partitions: partitioning.partitions,
            material: shape.material.flatMap(materialTypes.material(forHavokMaterial:)),
            layer: placement.layer,
            isMeshTree: placement.isMeshTree,
            keyframed: placement.keyframed
        )
        accumulator.shapes.append(contentsOf: placed)
        accumulator.stats.shapeCount += 1
        accumulator.stats.triangleCount += placed.reduce(0) { $0 + $1.triangleCount }
        accumulator.stats.estimatedBytes += Self.estimatedBytes(of: shape.geometry)
    }

    nonisolated private func loadCollisionModel(
        _ placement: CellCollisionPlacement,
        library: NIFCollisionLibrary,
        stats: inout StaticCollisionStats
    ) -> NIFCollisionModel? {
        let path = placement.modelPath
        do {
            if let ammunition = placement.ammunition {
                return try library.model(path: path, ammunition: ammunition)
            }
            return try library.model(path: path)
        } catch {
            stats.loadFailureCount += 1
            let reason = String(describing: error)
            CellSceneBuilder.logger.warning(
                "collision model \(path, privacy: .public) failed: \(reason, privacy: .public)"
            )
            return nil
        }
    }

    nonisolated private static func estimatedBytes(of geometry: NIFCollisionGeometry) -> Int {
        switch geometry {
        case let .triangleSoup(vertices, indices):
            vertices.count * MemoryLayout<SIMD3<Float>>.stride
                + indices.count * MemoryLayout<UInt32>.stride
        case let .convexVertices(vertices, hullIndices):
            vertices.count * MemoryLayout<SIMD3<Float>>.stride
                + hullIndices.count * MemoryLayout<UInt32>.stride
        case .box, .sphere, .capsule:
            0
        }
    }
}
