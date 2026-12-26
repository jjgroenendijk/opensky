// How the stored tangents of a shape lie against its texture axes, so the axis and the sign
// each normal map channel takes can be checked on a real mesh.

import OpenSkyFormatsMesh
import simd

enum NIFTangentReport {
    /// The mean cosine between each stored vector and the directions in which U and V grow;
    /// empty for a shape without tangents.
    static func summary(of shape: NIFTriShape) -> String {
        guard
            shape.tangents.count == shape.positions.count,
            shape.bitangents.count == shape.positions.count,
            shape.uvs.count == shape.positions.count
        else { return "" }
        var sums = SIMD4<Float>.zero
        var corners: Float = 0
        for first in stride(from: 0, to: shape.indices.count - 2, by: 3) {
            let triangle = (first ..< first + 3).map { Int(shape.indices[$0]) }
            guard let axes = textureAxes(of: shape, triangle: triangle) else { continue }
            for index in triangle {
                let (tangent, bitangent) = (shape.tangents[index], shape.bitangents[index])
                sums += SIMD4(
                    simd_dot(tangent, axes.u), simd_dot(tangent, axes.v),
                    simd_dot(bitangent, axes.u), simd_dot(bitangent, axes.v)
                )
                corners += 1
            }
        }
        guard corners > 0 else { return "" }
        let mean = (sums / corners * 100).rounded(.toNearestOrAwayFromZero) / 100
        return ", tangent U \(mean.x) V \(mean.y), bitangent U \(mean.z) V \(mean.w)"
    }

    private static func textureAxes(
        of shape: NIFTriShape, triangle: [Int]
    ) -> (u: SIMD3<Float>, v: SIMD3<Float>)? {
        let edges = (
            shape.positions[triangle[1]] - shape.positions[triangle[0]],
            shape.positions[triangle[2]] - shape.positions[triangle[0]]
        )
        let steps = (
            shape.uvs[triangle[1]] - shape.uvs[triangle[0]],
            shape.uvs[triangle[2]] - shape.uvs[triangle[0]]
        )
        let area = steps.0.x * steps.1.y - steps.1.x * steps.0.y
        guard abs(area) > 1e-9 else { return nil }
        let alongU = (edges.0 * steps.1.y - edges.1 * steps.0.y) / area
        let alongV = (edges.1 * steps.0.x - edges.0 * steps.1.x) / area
        guard simd_length(alongU) > 1e-6, simd_length(alongV) > 1e-6 else { return nil }
        return (simd_normalize(alongU), simd_normalize(alongV))
    }
}
