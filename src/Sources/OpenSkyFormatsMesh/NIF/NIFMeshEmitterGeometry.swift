// Geometry of the shapes an `NiPSysMeshEmitter` births on. Skinned shapes use
// their bind pose. Layout: docs/skyrim/formats/nif-particles.md.

import Foundation
import simd

nonisolated enum NIFMeshEmitterGeometry {
    /// Bounds memory for a hostile file; vanilla emitter meshes are far smaller.
    static let maximumVertices = 65536

    /// The shape behind an emitter mesh ref; nil for a block type that holds none.
    static func shape(_ block: NIFBlock, _ file: NIFFile) throws -> NIFTriShape? {
        try file.triShape(of: block)
    }

    /// The shape with `transform` applied; nil for one without vertices or with too many.
    static func part(_ shape: NIFTriShape, transform: float4x4) -> MeshEmitterSource.Part? {
        guard !shape.positions.isEmpty, shape.positions.count <= maximumVertices else { return nil }
        var part = MeshEmitterSource.Part(transform: transform)
        let hasNormals = shape.normals.count == shape.positions.count
        let normalMatrix = simd_float3x3(
            SIMD3(transform.columns.0.x, transform.columns.0.y, transform.columns.0.z),
            SIMD3(transform.columns.1.x, transform.columns.1.y, transform.columns.1.z),
            SIMD3(transform.columns.2.x, transform.columns.2.y, transform.columns.2.z)
        ).inverse.transpose
        for (index, position) in shape.positions.enumerated() {
            let moved = transform * SIMD4(position, 1)
            part.positions.append(SIMD3(moved.x, moved.y, moved.z))
            if hasNormals {
                let normal = normalMatrix * shape.normals[index]
                let length = simd_length(normal)
                part.normals.append(length > 1e-6 ? normal / length : SIMD3(0, 0, 1))
            }
        }
        var index = 0
        while index + 2 < shape.indices.count {
            let triangle = SIMD3(
                UInt32(shape.indices[index]), UInt32(shape.indices[index + 1]),
                UInt32(shape.indices[index + 2])
            )
            index += 3
            guard triangle.max() < UInt32(shape.positions.count) else { continue }
            part.triangles.append(triangle)
        }
        return part
    }
}

nonisolated extension ParticleEmitter {
    func replacingShape(_ shape: Shape) -> ParticleEmitter {
        var emitter = self
        emitter.shape = shape
        return emitter
    }
}
