// A model with its bounding sphere: the smallest sphere that holds the spheres of all
// shapes, merged node by node. See docs/skyrim/rendering/actor-culling.md#bounding-spheres.

public import OpenSkyFormatsCore
import simd

nonisolated extension NIFFile {
    /// The flattened model and its sphere in model space; no sphere for a file without shapes.
    public func boundedModel() throws -> (model: Model, sphere: BoundingSphere?) {
        var flattener = try Flattener(file: self, skeleton: nil)
        for root in roots {
            try flattener.walk(from: root)
        }
        let model = Model(
            meshes: flattener.meshes, materials: flattener.materials,
            skippedShapeCount: flattener.skippedShapeCount,
            editorMarkerShapeCount: flattener.editorMarkerShapeCount
        )
        let walk = SphereWalk(file: self, flattener: flattener)
        return try (model, walk.merged(roots.filter { $0 >= 0 }.map { Int($0) }))
    }

    private struct SphereWalk {
        let file: NIFFile
        let hierarchy: NIFNodeHierarchy
        /// A skinned shape's sphere comes from its bones, not from the shape block.
        let skinned: [Int: BoundingSphere]

        init(file: NIFFile, flattener: Flattener) {
            self.file = file
            hierarchy = flattener.hierarchy
            skinned = zip(flattener.meshBlocks, flattener.meshes).reduce(into: [:]) {
                guard
                    let palette = $1.1.skinning.flatMap({ SkinningPalette($0) }),
                    let sphere = palette.bound(of: palette.bindPoseMatrices)
                else { return }
                $0[$1.0] = sphere.transformed(by: $1.1.transform)
            }
        }

        /// The spheres of `blocks` merged in order; one with radius 0 is left out. The
        /// hierarchy already refused a cycle and a tree that is too deep.
        func merged(_ blocks: [Int]) throws -> BoundingSphere? {
            var result: BoundingSphere?
            for block in blocks {
                guard let sphere = try sphere(of: block), sphere.radius > 0 else { continue }
                result = result.map { $0.merged(with: sphere) } ?? sphere
            }
            return result
        }

        private func sphere(of index: Int) throws -> BoundingSphere? {
            if let children = hierarchy.children[index] {
                return try merged(children)
            }
            if let sphere = skinned[index] {
                return sphere
            }
            guard
                file.blocks.indices.contains(index),
                Flattener.shapeTypes.contains(file.blocks[index].typeName),
                let shape = try file.triShape(of: file.blocks[index])
            else { return nil }
            let parent = hierarchy.parents[index].flatMap { hierarchy.worldTransforms[$0] }
                ?? file.walkParent(ofRoot: Int32(index))
            return BoundingSphere(
                center: shape.boundingSphereCenter, radius: shape.boundingSphereRadius
            ).transformed(by: parent * shape.object.localTransform)
        }
    }
}
