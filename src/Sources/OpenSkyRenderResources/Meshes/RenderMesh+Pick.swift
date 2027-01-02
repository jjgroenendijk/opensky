// The drawn mesh as the use key's exact test meets it.

public import OpenSkyFormatsCore
public import simd

nonisolated extension RenderMesh {
    /// The mesh at its present pose in a model placed by `place`, or nil when a cast of
    /// `length` from `start` leaves it out. With a unit `direction`, a mesh without a skin that
    /// the ray cannot meet is left out too, which saves reading its triangles.
    public func pickShape(
        placedBy place: float4x4, from start: SIMD3<Float>, within length: Float,
        along direction: SIMD3<Float>? = nil
    ) -> DrawnPickShape? {
        let model = place * localTransform
        if let sphere = posedBound?.transformed(by: model) {
            return sphere.isPickable(from: start, within: length) ? .sphere(sphere) : nil
        }
        // A mesh fixed to one bone, such as a sword, has no skin in its file.
        let bones = currentBoneMatrices
        guard bones.count <= 1 else { return nil }
        let node = model * (bones.first ?? matrix_identity_float4x4)
        let bound = BoundingSphere(
            center: localBounds.centre,
            radius: simd_distance(localBounds.min, localBounds.max) / 2
        ).transformed(by: node)
        guard bound.isPickable(from: start, within: length) else { return nil }
        if let direction, !bound.isMet(from: start, along: direction) { return nil }
        return .triangles(
            vertices: restPositions(), indices: triangleIndices().map(UInt32.init),
            transform: node
        )
    }
}
