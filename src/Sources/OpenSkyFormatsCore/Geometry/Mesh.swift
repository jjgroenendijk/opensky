// Engine-side geometry types, decoupled from any on-disk layout (AGENTS.md
// reverse-engineering discipline). Producer: NIF scene flatten
// (NIFFile.model()); consumer: the static-mesh render path.

import Foundation
public import simd

/// One drawable chunk: vertex arrays + triangle indices in mesh-local space,
/// the transform into model space, and a material slot resolved against the
/// owning Model. Attribute arrays are either empty or vertex-count sized.
nonisolated public struct Mesh: Sendable {
    public let name: String?
    /// Mesh-local -> model-root transform (column vectors, `M * v`; see
    /// docs/skyrim/world/coordinates.md).
    public let transform: float4x4
    public let positions: [SIMD3<Float>]
    public let normals: [SIMD3<Float>]
    public let tangents: [SIMD3<Float>]
    public let bitangents: [SIMD3<Float>]
    public let uvs: [SIMD2<Float>]
    /// RGBA in [0, 1].
    public let colors: [SIMD4<Float>]
    /// Flat triangle list, three indices per triangle, all < positions.count.
    public let indices: [UInt16]
    /// Index into the owning `Model.materials`.
    public let materialSlot: Int
    /// Nil for rigid geometry. Skinned meshes carry four influences per
    /// vertex + bind-pose matrices for the GPU skinning path.
    public let skinning: MeshSkinning?
    /// The index count of each detail level (`MeshLODLevels`); empty for one level.
    public let lodIndexCounts: [Int]
    /// The segment of an object LOD large-reference shape this piece came from; segment
    /// `k` holds the large references of one cell (docs/skyrim/formats/lod.md).
    public let objectLODSegment: Int?
    /// Nil unless the shape is rigid and hangs below an `NiBillboardNode`.
    public let billboard: MeshBillboard?
    /// Nil unless the shape is rigid and hangs below a `BSMultiBoundNode`.
    public var multiBound: MeshMultiBound?

    public init(
        name: String?,
        transform: float4x4,
        positions: [SIMD3<Float>],
        normals: [SIMD3<Float>],
        tangents: [SIMD3<Float>],
        bitangents: [SIMD3<Float>],
        uvs: [SIMD2<Float>],
        colors: [SIMD4<Float>],
        indices: [UInt16],
        materialSlot: Int,
        skinning: MeshSkinning? = nil,
        lodIndexCounts: [Int] = [],
        objectLODSegment: Int? = nil,
        billboard: MeshBillboard? = nil
    ) {
        self.name = name
        self.transform = transform
        self.positions = positions
        self.normals = normals
        self.tangents = tangents
        self.bitangents = bitangents
        self.uvs = uvs
        self.colors = colors
        self.indices = indices
        self.materialSlot = materialSlot
        self.skinning = skinning
        self.lodIndexCounts = lodIndexCounts
        self.objectLODSegment = objectLODSegment
        self.billboard = billboard
    }
}

/// The nearest `NiBillboardNode` above a rigid shape, in the shape's own frame. The vertex
/// shader turns the shape about the node so the node faces the camera by its mode
/// (docs/skyrim/formats/nif-sequences.md#billboard-nodes).
nonisolated public struct MeshBillboard: Equatable, Sendable {
    public let pivot: SIMD3<Float>
    /// The node's rest rotation.
    public let rotation: simd_quatf
    /// nif.xml `BillboardMode`.
    public let mode: UInt16

    public init(pivot: SIMD3<Float>, rotation: simd_quatf, mode: UInt16) {
        self.pivot = pivot
        self.rotation = rotation
        self.mode = mode
    }

    /// The node at `node` in the frame `shape` maps to the same space. Nil when the
    /// shape's transform cannot be inverted.
    public init?(node: float4x4, shape: float4x4, mode: UInt16) {
        guard abs(shape.determinant) > 1e-12 else { return nil }
        let local = shape.inverse * node
        let axes = [local.columns.0, local.columns.1, local.columns.2].map {
            simd_normalize(SIMD3($0.x, $0.y, $0.z))
        }
        guard axes.allSatisfy({ $0.x.isFinite && $0.y.isFinite && $0.z.isFinite }) else {
            return nil
        }
        self.init(
            pivot: SIMD3(local.columns.3.x, local.columns.3.y, local.columns.3.z),
            rotation: simd_quatf(simd_float3x3(axes[0], axes[1], axes[2])).normalized,
            mode: mode
        )
    }
}

nonisolated public struct MeshSkinning: Sendable {
    public let weights: [SIMD4<Float>]
    public let boneIndices: [SIMD4<UInt16>]
    public let bindPoseMatrices: [float4x4]
    /// Skin-instance bone order. Empty for synthetic/legacy meshes that do
    /// not opt into runtime animation.
    public let boneNames: [String]
    /// Gamebryo palette composition: rootParentToSkin * currentBone * skinToBone.
    public let rootParentToSkin: float4x4
    public let skinToBoneMatrices: [float4x4]
    /// The dismember partitions over `Mesh.indices`; empty for a plain skin instance.
    public let bodyParts: [MeshBodyPart]
    /// Each bone's bounding sphere in that bone's space: centre in xyz, radius in w.
    /// Empty when the skin carries none.
    public let boneSpheres: [SIMD4<Float>]
    /// Each bone's nearest ancestor among the skin's bones, or -1. Empty when unknown.
    public var boneParents: [Int32] = []
    /// The bones the wind moves; nil for a skin that is no tree's.
    public var treeBones: MeshTreeBones?
    /// The own bones of a model that hangs from one bone of an actor, such as a bow.
    public var modelRig: MeshModelRig?

    public init(
        weights: [SIMD4<Float>],
        boneIndices: [SIMD4<UInt16>],
        bindPoseMatrices: [float4x4],
        boneNames: [String] = [],
        rootParentToSkin: float4x4 = matrix_identity_float4x4,
        skinToBoneMatrices: [float4x4] = [],
        bodyParts: [MeshBodyPart] = [],
        boneSpheres: [SIMD4<Float>] = []
    ) {
        self.bodyParts = bodyParts
        self.boneSpheres = boneSpheres
        self.weights = weights
        self.boneIndices = boneIndices
        self.bindPoseMatrices = bindPoseMatrices
        self.boneNames = boneNames
        self.rootParentToSkin = rootParentToSkin
        self.skinToBoneMatrices = skinToBoneMatrices
    }
}

/// Bones that only the model itself has. Its skin names the bone it hangs from instead.
nonisolated public struct MeshModelRig: Equatable, Sendable {
    /// In the order of the skin's bones.
    public let boneNames: [String]
    public let skinToBoneMatrices: [float4x4]

    public init(boneNames: [String], skinToBoneMatrices: [float4x4]) {
        self.boneNames = boneNames
        self.skinToBoneMatrices = skinToBoneMatrices
    }
}

/// Which bones of a tree's skin the wind moves (docs/skyrim/world/trees.md#bones).
nonisolated public struct MeshTreeBones: Equatable, Sendable {
    /// Each skin bone's place in the tree's list of moving bones, or -1.
    public let ranks: [Int32]
    /// The length of that list, which also counts bones the skin does not use.
    public let movingCount: Int32

    public init(ranks: [Int32], movingCount: Int32) {
        self.ranks = ranks
        self.movingCount = movingCount
    }
}

nonisolated extension MeshSkinning {
    /// What the shader reads of bone `index` beside its pivot: its parent's index plus 1, and
    /// 4096 times its rank plus 1, each 0 for none. A float holds both exactly.
    public func treeBoneLink(of index: Int) -> Float {
        func plusOne(_ values: [Int32]) -> Int32 {
            index < values.count ? min(max(values[index], -1) + 1, 4095) : 0
        }
        return Float(plusOne(boneParents) + 4096 * plusOne(treeBones?.ranks ?? []))
    }
}

/// One dismember partition: a body part ID (nif.xml `BSDismemberBodyPartType`, such as
/// 32 for the body) over a range of `Mesh.indices`, in index units.
nonisolated public struct MeshBodyPart: Equatable, Sendable {
    public let bodyPart: UInt16
    public let indices: Range<Int>

    public init(bodyPart: UInt16, indices: Range<Int>) {
        self.bodyPart = bodyPart
        self.indices = indices
    }
}

/// One loaded asset: every drawable mesh plus the materials they index.
/// Shapes referencing the same shader/alpha property blocks share one
/// material slot, ready for instancing.
nonisolated public struct Model: Sendable {
    public let meshes: [Mesh]
    public let materials: [Material]
    /// Shapes dropped during flatten (unsupported or empty) — surfaced so scene
    /// build can report skips instead of silently thinning
    /// geometry.
    public let skippedShapeCount: Int
    /// Editor-only shapes left out on purpose, as the game hides them.
    public let editorMarkerShapeCount: Int
    /// The shader keys of the model's sequences; filled only for a copy that a graph poses.
    public var sequenceTracks: [SequenceMaterialTrack] = []

    public init(
        meshes: [Mesh],
        materials: [Material],
        skippedShapeCount: Int,
        editorMarkerShapeCount: Int = 0
    ) {
        self.meshes = meshes
        self.materials = materials
        self.skippedShapeCount = skippedShapeCount
        self.editorMarkerShapeCount = editorMarkerShapeCount
    }
}
