// Bind-pose skin decode into `MeshSkinning`. SSE has two bone-index spaces: the
// top-level vertex stream uses skin-instance indices, and each partition uses
// indices into its own bone palette. Details: docs/skyrim/formats/nif-skinning.md.

import Foundation
import OpenSkyFormatsCore
import simd

nonisolated extension NIFFile.Flattener {
    /// Gamebryo bind formula:
    /// rootParentToSkin * currentBoneToRootParent * skinToBoneBind.
    func resolveSkinnedGeometry(
        shape: NIFTriShape,
        usesNodeReferencePose: Bool,
        bakesNodePose: Bool = false
    ) throws -> NIFFile.FlattenerShapeGeometry {
        let instanceBlock = try block(at: Int(shape.skinRef))
        guard
            ["NiSkinInstance", "BSDismemberSkinInstance"]
                .contains(instanceBlock.typeName)
        else {
            throw NIFError.malformed("shape skin ref is not a skin instance")
        }
        let instance = try NIFSkinInstance(
            data: instanceBlock.data,
            isDismember: instanceBlock.typeName == "BSDismemberSkinInstance"
        )
        let dataBlock = try typedBlock(ref: instance.dataRef, type: "NiSkinData")
        let partitionBlock = try typedBlock(
            ref: instance.skinPartitionRef,
            type: "NiSkinPartition"
        )
        let skinData = try NIFSkinData(data: dataBlock.data)
        let partition = try NIFSkinPartition(
            data: partitionBlock.data,
            header: file.header,
            shapeVertexCount: shape.vertexCount > 0 ? shape.vertexCount : nil
        )
        guard skinData.bones.count == instance.boneRefs.count else {
            throw NIFError.malformed("skin data/instance bone counts differ")
        }

        var arrays = Self.mergedArrays(shape: shape, stored: partition.vertices)
        let parted = Self.bodyPartTriangles(
            instance: instance, partition: partition, shapeIndexCount: shape.indices.count
        )
        let triangles = parted?.triangles ?? (shape.indices.isEmpty
            ? partition.partitions.flatMap(\.triangleIndices) : shape.indices)
        let skinning = try resolveSkinning(
            geometry: (arrays, triangles),
            partition: partition,
            skin: (instance, skinData),
            usesNodeReferencePose: usesNodeReferencePose
        ).withBodyParts(parted?.parts ?? [])
        if bakesNodePose, !usesNodeReferencePose {
            arrays = try nodePosed(arrays, skin: (instance, skinData), skinning: skinning)
        }
        return NIFFile.FlattenerShapeGeometry(
            positions: arrays.positions,
            normals: arrays.normals,
            tangents: arrays.tangents,
            bitangents: arrays.bitangents,
            uvs: arrays.uvs,
            colors: arrays.colors,
            indices: triangles,
            skinning: skinning
        )
    }

    /// BSDynamicTriShape keeps positions in its appended Vector4 array,
    /// while FaceGen's NiSkinPartition top-level stream keeps UVs,
    /// normals, colors, and influences with the vertex bit clear.
    /// Ordinary skinned BSTriShape keeps every array in the partition.
    private static func mergedArrays(
        shape: NIFTriShape, stored: NIFTriShape.VertexArrays
    ) -> NIFTriShape.VertexArrays {
        NIFTriShape.VertexArrays(
            positions: shape.positions.isEmpty ? stored.positions : shape.positions,
            uvs: shape.uvs.isEmpty ? stored.uvs : shape.uvs,
            normals: shape.normals.isEmpty ? stored.normals : shape.normals,
            tangents: shape.tangents.isEmpty ? stored.tangents : shape.tangents,
            bitangents: shape.bitangents.isEmpty ? stored.bitangents : shape.bitangents,
            colors: shape.colors.isEmpty ? stored.colors : shape.colors,
            boneWeights: shape.boneWeights.isEmpty ? stored.boneWeights : shape.boneWeights,
            boneIndices: shape.boneIndices.isEmpty ? stored.boneIndices : shape.boneIndices
        )
    }

    /// A tree's bones can stand apart from its skin bind data, and the game draws the
    /// bones' pose. Baking it keeps the bounds, the shadows, and the draw in one place.
    private func nodePosed(
        _ arrays: NIFTriShape.VertexArrays,
        skin: (instance: NIFSkinInstance, data: NIFSkinData),
        skinning: MeshSkinning
    ) throws -> NIFTriShape.VertexArrays {
        let palette = try bindPoseMatrices(
            instance: skin.instance, data: skin.data, usesNodeReferencePose: true
        )
        return Self.posed(arrays, by: palette, skinning: skinning)
    }

    /// The vertex arrays moved by a bone palette, each vertex by its weighted bones.
    static func posed(
        _ arrays: NIFTriShape.VertexArrays, by palette: [float4x4], skinning: MeshSkinning
    ) -> NIFTriShape.VertexArrays {
        var result = arrays
        for index in arrays.positions.indices {
            var matrix = float4x4()
            for influence in 0 ..< 4 {
                let bone = Int(skinning.boneIndices[index][influence])
                matrix += skinning.weights[index][influence] * palette[bone]
            }
            let point = matrix * SIMD4(arrays.positions[index], 1)
            result.positions[index] = SIMD3(point.x, point.y, point.z)
            let linear = float3x3(
                SIMD3(matrix.columns.0.x, matrix.columns.0.y, matrix.columns.0.z),
                SIMD3(matrix.columns.1.x, matrix.columns.1.y, matrix.columns.1.z),
                SIMD3(matrix.columns.2.x, matrix.columns.2.y, matrix.columns.2.z)
            )
            func turned(_ vectors: [SIMD3<Float>]) -> SIMD3<Float>? {
                guard index < vectors.count else { return nil }
                let vector = linear * vectors[index]
                let length = simd_length(vector)
                return length > .ulpOfOne ? vector / length : vectors[index]
            }
            if let normal = turned(arrays.normals) {
                result.normals[index] = normal
            }
            if let tangent = turned(arrays.tangents) {
                result.tangents[index] = tangent
            }
            if let bitangent = turned(arrays.bitangents) {
                result.bitangents[index] = bitangent
            }
        }
        return result
    }

    private func resolveSkinning(
        geometry: (arrays: NIFTriShape.VertexArrays, triangles: [UInt16]),
        partition: NIFSkinPartition,
        skin: (instance: NIFSkinInstance, data: NIFSkinData),
        usesNodeReferencePose: Bool
    ) throws -> MeshSkinning {
        let (instance, data) = skin
        let arrays = geometry.arrays
        let triangles = geometry.triangles
        let vertexCount = arrays.positions.count
        let hasGlobalInfluences = arrays.boneWeights.count == vertexCount
            && arrays.boneIndices.count == vertexCount
        var accumulator = InfluenceAccumulator(
            vertexCount: vertexCount,
            arrays: arrays,
            hasGlobalInfluences: hasGlobalInfluences,
            boneCount: instance.boneRefs.count
        )
        for submesh in partition.partitions {
            try accumulator.add(submesh: submesh)
        }
        let remapped = accumulator.boneIndices
        let resolvedWeights = accumulator.weights
        guard triangles.allSatisfy({ remapped[Int($0)] != nil }) else {
            throw NIFError.malformed("drawn skin vertex is absent from partition maps")
        }
        let resolvedIndices = remapped.map { $0 ?? .zero }
        let weights = try resolvedWeights.map { try Self.normalizedWeights($0 ?? .zero) }
        let matrices = try bindPoseMatrices(
            instance: instance,
            data: data,
            usesNodeReferencePose: usesNodeReferencePose
        )
        var skinning = MeshSkinning(
            weights: weights,
            boneIndices: resolvedIndices,
            bindPoseMatrices: matrices,
            boneNames: boneNames(instance: instance),
            rootParentToSkin: data.rootParentToSkin.matrix,
            skinToBoneMatrices: data.bones.map(\.skinToBone.matrix),
            boneSpheres: data.bones.map { SIMD4($0.boundingSphereCenter, $0.boundingSphereRadius) }
        )
        skinning.boneParents = Self.boneParents(
            boneRefs: instance.boneRefs, parents: hierarchy.parents
        )
        skinning.treeBones = treeNode.map {
            Self.treeBones(boneRefs: instance.boneRefs, moving: $0.movingBoneRefs)
        }
        return skinning
    }

    /// Each bone's nearest ancestor node that is also a bone of the skin, as its index in
    /// `boneRefs`, or -1.
    static func boneParents(boneRefs: [Int32], parents: [Int: Int]) -> [Int32] {
        var indexOfBlock: [Int: Int32] = [:]
        for (index, reference) in boneRefs.enumerated() where reference >= 0 {
            indexOfBlock[Int(reference)] = indexOfBlock[Int(reference)] ?? Int32(index)
        }
        return boneRefs.map { reference in
            var current = parents[Int(reference)]
            var depth = 0
            while let block = current, depth < 64 {
                if let index = indexOfBlock[block] {
                    return index
                }
                current = parents[block]
                depth += 1
            }
            return -1
        }
    }

    /// Where each bone of the skin stands in the tree's list of moving bones.
    static func treeBones(boneRefs: [Int32], moving: [Int32]) -> MeshTreeBones {
        MeshTreeBones(
            ranks: boneRefs.map { reference in
                guard reference >= 0 else { return -1 }
                return moving.firstIndex(of: reference).map(Int32.init) ?? -1
            },
            movingCount: Int32(moving.count)
        )
    }

    /// The triangles in partition order with each partition's body part, when every
    /// partition names one and together they hold every triangle of the shape.
    static func bodyPartTriangles(
        instance: NIFSkinInstance, partition: NIFSkinPartition, shapeIndexCount: Int
    ) -> (triangles: [UInt16], parts: [MeshBodyPart])? {
        let submeshes = partition.partitions
        guard
            !instance.bodyPartitions.isEmpty,
            instance.bodyPartitions.count == submeshes.count
        else { return nil }
        let total = submeshes.reduce(0) { $0 + $1.triangleIndices.count }
        guard total > 0, shapeIndexCount == 0 || total == shapeIndexCount else { return nil }
        var triangles: [UInt16] = []
        triangles.reserveCapacity(total)
        var parts: [MeshBodyPart] = []
        for (submesh, body) in zip(submeshes, instance.bodyPartitions) {
            let start = triangles.count
            triangles.append(contentsOf: submesh.triangleIndices)
            parts.append(MeshBodyPart(bodyPart: body.bodyPart, indices: start ..< triangles.count))
        }
        return (triangles, parts)
    }

    private func boneNames(instance: NIFSkinInstance) -> [String] {
        instance.boneRefs.map { reference in
            guard reference >= 0 else { return "" }
            return hierarchy.names[Int(reference)] ?? ""
        }
    }

    /// Normalizes one vertex's four influences. A zero sum keeps zero weights
    /// (the vertex collapses, as on hardware) instead of failing the mesh; a
    /// non-finite sum is corrupt and throws.
    private static func normalizedWeights(_ value: SIMD4<Float>) throws -> SIMD4<Float> {
        let sum = value.x + value.y + value.z + value.w
        guard sum.isFinite else {
            throw NIFError.malformed("drawn skin vertex has a non-finite total weight")
        }
        guard sum > .ulpOfOne else { return .zero }
        return value / sum
    }

    private func bindPoseMatrices(
        instance: NIFSkinInstance,
        data: NIFSkinData,
        usesNodeReferencePose: Bool
    ) throws -> [float4x4] {
        guard
            instance.skeletonRootRef >= 0,
            hierarchy.worldTransforms[Int(instance.skeletonRootRef)] != nil,
            abs(data.rootParentToSkin.matrix.determinant) > .ulpOfOne
        else {
            throw NIFError.malformed("skin skeleton root is unresolved or singular")
        }
        return try zip(instance.boneRefs, data.bones).map { boneRef, bone in
            guard boneRef >= 0 else {
                throw NIFError.malformed("skin bone node is unresolved")
            }
            let index = Int(boneRef)
            guard
                let nodeBoneToRootParent = hierarchy.worldTransforms[index],
                abs(bone.skinToBone.matrix.determinant) > .ulpOfOne
            else {
                throw NIFError.malformed("skin bone node is unresolved")
            }
            if let skeleton {
                guard
                    let name = hierarchy.names[index],
                    skeleton.boneTransforms[name] != nil
                else {
                    throw NIFError.malformed("skin bone is absent from skeleton")
                }
            }
            // FaceGen dynamic shapes keep some parts (notably mouth) in bone
            // space; their own NPC Head/Spine nodes carry current pose.
            // Ordinary body positions are already authored in bind space;
            // reconstructing current from inverse-bind preserves them.
            let currentBoneToRootParent = if usesNodeReferencePose {
                nodeBoneToRootParent
            } else {
                data.rootParentToSkin.matrix.inverse * bone.skinToBone.matrix.inverse
            }
            return data.rootParentToSkin.matrix
                * currentBoneToRootParent
                * bone.skinToBone.matrix
        }
    }

    private func typedBlock(ref: Int32, type: String) throws -> NIFBlock {
        guard ref >= 0 else {
            throw NIFError.malformed("missing \(type) ref")
        }
        let result = try block(at: Int(ref))
        guard result.typeName == type else {
            throw NIFError.malformed("block ref \(ref) is not \(type)")
        }
        return result
    }

    func block(at index: Int) throws -> NIFBlock {
        guard index < file.blocks.count else {
            throw NIFError.malformed(
                "block ref \(index) out of range (\(file.blocks.count) blocks)"
            )
        }
        return file.blocks[index]
    }
}

/// Merges each partition's per-vertex influences into shared global arrays,
/// honouring both SSE index spaces and detecting shared-vertex conflicts.
nonisolated private struct InfluenceAccumulator {
    var boneIndices: [SIMD4<UInt16>?]
    var weights: [SIMD4<Float>?]
    let arrays: NIFTriShape.VertexArrays
    let hasGlobalInfluences: Bool
    let boneCount: Int

    init(
        vertexCount: Int,
        arrays: NIFTriShape.VertexArrays,
        hasGlobalInfluences: Bool,
        boneCount: Int
    ) {
        boneIndices = .init(repeating: nil, count: vertexCount)
        weights = .init(repeating: nil, count: vertexCount)
        self.arrays = arrays
        self.hasGlobalInfluences = hasGlobalInfluences
        self.boneCount = boneCount
    }

    mutating func add(submesh: NIFSkinPartition.Partition) throws {
        let hasLocalInfluences = submesh.vertexWeights.count == submesh.vertexMap.count
            && submesh.boneIndices.count == submesh.vertexMap.count
        guard hasGlobalInfluences || hasLocalInfluences else {
            throw NIFError.malformed("skinned vertex stream lacks four influences")
        }
        for (local, globalIndex) in submesh.vertexMap.enumerated() {
            let global = Int(globalIndex)
            let mapped: SIMD4<UInt16>
            let vertexWeights: SIMD4<Float>
            // The two index spaces can disagree; trust the one that carries
            // weight. Some vanilla vertices have zero weight in the global
            // stream only (docs/skyrim/formats/nif-skinning.md).
            let globalIsEmpty = hasGlobalInfluences
                && Self.isEmpty(arrays.boneWeights[global])
            if hasGlobalInfluences, !(globalIsEmpty && hasLocalInfluences) {
                mapped = try Self.validateGlobalBoneIndices(
                    arrays.boneIndices[global],
                    boneCount: boneCount
                )
                vertexWeights = arrays.boneWeights[global]
            } else {
                mapped = try Self.remapBoneIndices(
                    submesh.boneIndices[local],
                    palette: submesh.bonePalette,
                    boneCount: boneCount
                )
                vertexWeights = submesh.vertexWeights[local]
            }
            if let prior = boneIndices[global], prior != mapped {
                throw NIFError.unsupported(
                    "shared skin vertex uses different partition palettes"
                )
            }
            if let prior = weights[global], prior != vertexWeights {
                throw NIFError.unsupported(
                    "shared skin vertex uses different partition weights"
                )
            }
            boneIndices[global] = mapped
            weights[global] = vertexWeights
        }
    }

    /// Whether one vertex's four influences carry no weight at all.
    private static func isEmpty(_ value: SIMD4<Float>) -> Bool {
        let sum = value.x + value.y + value.z + value.w
        return !sum.isFinite || sum <= .ulpOfOne
    }

    /// Validates already-global influence indices from the top-level SSE
    /// vertex stream. These index the skin instance's bone list directly,
    /// so there is no palette hop — only a bounds check against bone count.
    private static func validateGlobalBoneIndices(
        _ source: SIMD4<UInt16>,
        boneCount: Int
    ) throws -> SIMD4<UInt16> {
        for influence in 0 ..< 4 {
            guard Int(source[influence]) < boneCount else {
                throw NIFError.malformed("skin bone index out of range")
            }
        }
        return source
    }

    private static func remapBoneIndices(
        _ source: SIMD4<UInt16>,
        palette: [UInt16],
        boneCount: Int
    ) throws -> SIMD4<UInt16> {
        var result = SIMD4<UInt16>.zero
        for influence in 0 ..< 4 {
            let paletteIndex = Int(source[influence])
            guard paletteIndex < palette.count else {
                throw NIFError.malformed("vertex bone palette index out of range")
            }
            let bone = palette[paletteIndex]
            guard Int(bone) < boneCount else {
                throw NIFError.malformed("skin bone index out of range")
            }
            result[influence] = bone
        }
        return result
    }
}
