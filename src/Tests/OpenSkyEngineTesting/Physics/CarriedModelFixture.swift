// A carried model with one box body, such as a shield's.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable public import OpenSkyFormatsMesh
public import OpenSkyPhysics
import simd

nonisolated public enum CarriedModelFixture {
    public static func box(
        halfExtents: SIMD3<Float>, at offset: SIMD3<Float> = .zero, scale: Float = 1
    ) -> CarriedModelBody? {
        CarriedModelBody(
            model: model(.box(halfExtents: halfExtents), at: offset), scale: scale
        )
    }

    /// One body of `geometry`; `carrier` makes it a phantom, which is not solid.
    public static func model(
        _ geometry: NIFCollisionGeometry, at offset: SIMD3<Float> = .zero,
        material: UInt32? = nil, carrier: NIFCollisionCarrier = .collisionObject
    ) -> NIFCollisionModel {
        let filter = NIFCollisionFilter(layer: 5, flags: 0, group: 0)
        return NIFCollisionModel(
            bodies: [NIFCollisionBody(
                targetBlock: 0, targetName: "SHIELD", bodyBlock: 1, carrier: carrier,
                collisionObjectFlags: 0, worldFilter: filter, rigidBodyFilter: filter,
                entityResponse: 1, rigidBodyResponse: 1,
                dynamics: RagdollSkeletonFixture.dynamics, constraints: [], bodyFlags: 0,
                transform: MatrixMath.translation(offset),
                shapes: [NIFCollisionShape(
                    transform: matrix_identity_float4x4, geometry: geometry, material: material
                )]
            )],
            unsupportedReachableBlocks: [:], decodeFailures: []
        )
    }
}
