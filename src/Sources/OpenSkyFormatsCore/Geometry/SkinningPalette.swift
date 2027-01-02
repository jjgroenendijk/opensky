// The Gamebryo bone-palette composition, kept away from Metal so tests can
// check it without a device:
//     palette[i] = rootParentToSkin * currentBone[i] * skinToBone[i]
// With the bind transform as current bone the factors cancel. Details:
// docs/skyrim/formats/nif-skinning.md.

public import simd

/// The metadata one skinned mesh needs to be re-posed at runtime, plus the
/// composition itself. Built once per mesh from `MeshSkinning`.
nonisolated public struct SkinningPalette: Sendable {
    /// Skin-instance bone order — the names a skeleton pose is matched by.
    public let boneNames: [String]
    public let rootParentToSkin: float4x4
    public private(set) var skinToBoneMatrices: [float4x4]
    public private(set) var modelRig: MeshModelRig?
    /// The verified NIF bind palette, and the fallback for any bone the pose
    /// does not name.
    public let bindPoseMatrices: [float4x4]
    /// Each bone's bounding sphere in skin space, so a palette matrix places it: centre
    /// in xyz, radius in w. Empty when the skin carries none.
    public let boneSpheres: [SIMD4<Float>]

    /// One composed pose: the palette to upload, and how many of its bones the
    /// pose actually named.
    public struct Posed: Sendable {
        public let matrices: [float4x4]
        public let matchedBoneCount: Int
    }

    public init(
        boneNames: [String],
        rootParentToSkin: float4x4,
        skinToBoneMatrices: [float4x4],
        bindPoseMatrices: [float4x4],
        boneSpheres: [SIMD4<Float>] = []
    ) {
        self.boneNames = boneNames
        self.rootParentToSkin = rootParentToSkin
        self.skinToBoneMatrices = skinToBoneMatrices
        self.bindPoseMatrices = bindPoseMatrices
        self.boneSpheres = boneSpheres.count == skinToBoneMatrices.count
            ? zip(boneSpheres, skinToBoneMatrices).map(Self.skinSpaceSphere)
            : []
    }

    /// A bone-space sphere moved into skin space, where `palette[i]` = `rootParentToSkin *
    /// currentBone[i] * skinToBone[i]` places it as `rootParentToSkin * currentBone[i]` would.
    private static func skinSpaceSphere(
        _ sphere: SIMD4<Float>,
        skinToBone: float4x4
    ) -> SIMD4<Float> {
        let center = skinToBone.inverse * SIMD4(sphere.x, sphere.y, sphere.z, 1)
        let scale = BoundingSphere.largestScale(of: skinToBone)
        return SIMD4(center.x, center.y, center.z, scale > 0 ? sphere.w / scale : sphere.w)
    }

    /// Where each bone sits in the bind pose, in the space the skinned vertices land in:
    /// `palette[i] * inverse(skinToBone[i])` applied to the bone's origin.
    public var bindBonePivots: [SIMD3<Float>] {
        zip(bindPoseMatrices, skinToBoneMatrices).map { bind, skinToBone in
            let pivot = bind * skinToBone.inverse * SIMD4<Float>(0, 0, 0, 1)
            return SIMD3(pivot.x, pivot.y, pivot.z)
        }
    }

    /// The posed bone spheres merged in bone order, in the space the skinned vertices land
    /// in before the mesh's own transform. Nil without bone spheres.
    public func bound(of matrices: [float4x4]) -> BoundingSphere? {
        guard !boneSpheres.isEmpty, matrices.count == boneSpheres.count else { return nil }
        var merged: BoundingSphere?
        for (sphere, matrix) in zip(boneSpheres, matrices) {
            let posed = BoundingSphere(
                center: SIMD3(sphere.x, sphere.y, sphere.z),
                radius: sphere.w
            )
            .transformed(by: matrix)
            merged = merged.map { $0.merged(with: posed) } ?? posed
        }
        return merged
    }

    /// Nil for a mesh that carries no runtime-pose metadata: a synthetic or
    /// legacy skin whose three arrays do not agree on a bone count cannot be
    /// re-posed, and a partial palette would be worse than none.
    public init?(_ skinning: MeshSkinning) {
        let boneCount = skinning.bindPoseMatrices.count
        guard
            skinning.boneNames.count == boneCount,
            skinning.skinToBoneMatrices.count == boneCount
        else { return nil }
        self.init(
            boneNames: skinning.boneNames,
            rootParentToSkin: skinning.rootParentToSkin,
            skinToBoneMatrices: skinning.skinToBoneMatrices,
            bindPoseMatrices: skinning.bindPoseMatrices,
            boneSpheres: skinning.boneSpheres
        )
        modelRig = skinning.modelRig
    }

    /// This palette with the model's own bones at `bones`, in the space of the model's root.
    /// A bone that `bones` does not name keeps its rest. Nil for a model without own bones.
    public func bending(_ bones: [String: float4x4]) -> SkinningPalette? {
        guard let modelRig else { return nil }
        var bent = self
        for (index, name) in modelRig.boneNames.enumerated() {
            if let place = bones[name] {
                bent.skinToBoneMatrices[index] = place * modelRig.skinToBoneMatrices[index]
            }
        }
        return bent
    }

    /// Composes an animated skeleton-world pose, keyed by bone name, into a
    /// palette. Unmatched helper and NIF-only bones keep their bind matrix. A name
    /// that differs only in case matches, as `SkeletonBoneIndex` does.
    public func posed(by transformsByName: [String: float4x4]) -> Posed {
        var matrices = bindPoseMatrices
        var matchedBoneCount = 0
        var folded: [String: float4x4]?
        for index in boneNames.indices {
            var found = transformsByName[boneNames[index]]
            if found == nil {
                let byFoldedName = folded ?? Self.foldingNames(of: transformsByName)
                folded = byFoldedName
                found = byFoldedName[boneNames[index].lowercased()]
            }
            guard let current = found else { continue }
            matrices[index] = rootParentToSkin * current * skinToBoneMatrices[index]
            matchedBoneCount += 1
        }
        return Posed(matrices: matrices, matchedBoneCount: matchedBoneCount)
    }

    private static func foldingNames(of named: [String: float4x4]) -> [String: float4x4] {
        var folded: [String: float4x4] = [:]
        for (name, matrix) in named.sorted(by: { $0.key < $1.key }) {
            let key = name.lowercased()
            if folded[key] == nil {
                folded[key] = matrix
            }
        }
        return folded
    }

    /// The skeleton bone each palette bone takes its pose from, or -1 when the
    /// skeleton does not name it. Built once per skeleton a mesh binds to.
    public func skeletonIndices(in bones: SkeletonBoneIndex) -> [Int] {
        boneNames.map { bones.index(of: $0) ?? -1 }
    }

    /// Composes `pose` into `matrices` in place through `skeletonIndices(in:)`.
    /// An unmapped or unposed bone keeps its bind matrix. Returns the matched count.
    public func pose(
        _ pose: SkeletonPose,
        through skeletonIndices: [Int],
        into matrices: inout [float4x4]
    ) -> Int {
        if matrices.count != bindPoseMatrices.count {
            matrices = bindPoseMatrices
        }
        var matchedBoneCount = 0
        for index in boneNames.indices {
            let source = index < skeletonIndices.count ? skeletonIndices[index] : -1
            guard source >= 0, source < pose.matrices.count else {
                matrices[index] = bindPoseMatrices[index]
                continue
            }
            matrices[index] = rootParentToSkin * pose.matrices[source] * skinToBoneMatrices[index]
            matchedBoneCount += 1
        }
        return matchedBoneCount
    }
}
