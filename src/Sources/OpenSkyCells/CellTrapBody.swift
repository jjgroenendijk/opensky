// The bodies of placed references that can hit as a trap: those on layers 14 and 16, volumes
// included. See docs/skyrim/physics/traps.md#trap-contact.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
public import OpenSkyPhysics
public import simd

nonisolated public struct CellTrapBody: Sendable {
    public let reference: FormID
    /// The body's place in its mesh.
    public let index: Int
    /// The block of the node that carries the body.
    let targetBlock: Int
    /// Where the build placed the reference, with and without its scale.
    let placement: float4x4
    let rigidPlacement: float4x4
    /// The body where the build placed it.
    let built: TrapBody
    /// The moving part that carries the body. Nil for a part that never moves by itself.
    var leaf: Int?

    /// The body moved with its part, or else with the whole reference.
    public func posed(
        leafDeltas: [float4x4]?, scripted: ScriptedCollisionMove?, parentMove: float4x4? = nil
    ) -> TrapBody {
        if let leaf, let leafDeltas, leafDeltas.indices.contains(leaf) {
            return moved(by: placement * leafDeltas[leaf] * placement.inverse)
        }
        if let scripted {
            return moved(by: scripted.pose * rigidPlacement.inverse)
        }
        return parentMove.map(moved(by:)) ?? built
    }

    private func moved(by delta: float4x4) -> TrapBody {
        let center = delta * SIMD4(built.centerOfMass, 1)
        return TrapBody(
            shapes: built.shapes.map {
                TrapBodyShape(shape: $0.shape.moved(by: delta), material: $0.material)
            },
            centerOfMass: SIMD3(center.x, center.y, center.z), motionNumber: built.motionNumber
        )
    }
}

nonisolated extension CellDoorCollision {
    /// The world move of a reference hung from this one, since the build placed it.
    public func childMove(of child: FormID, leafDeltas: [float4x4]?) -> float4x4? {
        guard let place = children.firstIndex(of: child), let leafDeltas else { return nil }
        let leaf = leaves.count - children.count + place
        guard leafDeltas.indices.contains(leaf) else { return nil }
        return placement * leafDeltas[leaf] * placement.inverse
    }
}

nonisolated extension NIFCollisionBody {
    /// A body without collision, or on another layer, never hits.
    var isTrapBody: Bool {
        let layer = phantomLayer.map { UInt8(truncatingIfNeeded: $0) } ?? collisionLayer
        return !hasNoCollision && TrapBody.layers.contains(layer)
    }

    /// The body at `placement`, with the motion number it has there.
    func trapBody(
        at index: Int, placement: CellCollisionPlacement, motionNumber: Int32
    ) -> CellTrapBody {
        let world = placement.transform * transform
        let center = world * SIMD4(dynamics.centerOfMass, 1)
        let place = placement.placement
        return CellTrapBody(
            reference: placement.reference, index: index, targetBlock: Int(targetBlock),
            placement: placement.transform,
            rigidPlacement: MatrixMath.placement(
                position: place.position, rotation: place.rotation, scale: 1
            ),
            built: TrapBody(
                shapes: shapes.flatMap { shape in
                    StaticCollisionShape.placed(
                        reference: placement.reference, transform: world * shape.transform,
                        geometry: shape.geometry
                    ).map {
                        TrapBodyShape(
                            shape: $0, material: Int32(bitPattern: shape.material ?? 0)
                        )
                    }
                },
                centerOfMass: SIMD3(center.x, center.y, center.z), motionNumber: motionNumber
            )
        )
    }
}
