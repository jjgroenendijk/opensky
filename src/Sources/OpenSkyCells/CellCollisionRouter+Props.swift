// Objects with joints in a cell build: one body for each moving node, and the joints
// (docs/opensky/physics/dynamic-bodies.md#objects-with-joints).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldState
import simd

nonisolated extension CellSceneBuilder.CellCollisionRouter {
    /// The bodies of a placed object with joints, or nil for one without them.
    func jointedPlacements(
        of model: NIFCollisionModel, placement: CellCollisionPlacement,
        materialTypes: MaterialTypeIndex, navigationPieces: [NavigationObstaclePiece]
    ) -> [DynamicBodyPlacement]? {
        guard
            owner.simulatesDynamicBodies, let key = placement.key,
            let prop = JointedPropDefinition(
                model: model, referenceScale: placement.scale, materials: materialTypes,
                forcesSimulation: placement.motionType == .dynamic,
                simulates: Self.simulates(under: placement.motionType)
            )
        else { return nil }
        let orientation = simd_quatf(MatrixMath.placement(
            position: .zero, rotation: placement.placement.rotation, scale: 1
        ))
        return prop.parts.map { part, body in
            var body = body
            body.skipsSettling = placement.skipsSettling
            body.navigationPieces = navigationPieces.filter { piece in
                !part.isAnchor && model.bodies.contains {
                    $0.targetBlock == piece.block && $0.targetName?.lowercased() == part.node
                }
            }
            var placed = DynamicBodyPlacement(
                key: key, reference: placement.reference, definition: body,
                originPosition: placement.placement.position, orientation: orientation
            )
            placed.part = part
            placed.joints = part.index == 0 ? prop.joints : []
            return placed
        }
    }
}
