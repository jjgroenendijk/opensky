// A living actor's hit bodies follow its animated bones (keyframed), so other characters
// collide with them where the animation holds them
// (docs/skyrim/physics/character-contacts.md).

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import simd

nonisolated extension RagdollDefinition {
    /// Every hit body's shapes at the pose the animation holds. `animatedBoneMatrices` are in
    /// actor space; `actorToWorld` places that space. A bone the pose lacks adds nothing.
    public func keyframedShapes(
        animatedBoneMatrices: [float4x4], actorToWorld: float4x4,
        owner: HitBodyOwner
    ) -> [StaticCollisionShape] {
        bones.flatMap { bone -> [StaticCollisionShape] in
            guard
                animatedBoneMatrices.indices.contains(bone.boneIndex),
                let pose = RagdollPose(
                    matrix: actorToWorld * animatedBoneMatrices[bone.boneIndex]
                        * bone.bindBoneInverse
                )
            else { return [] }
            return DynamicBody(
                key: owner.key, reference: owner.reference, cell: owner.cell,
                definition: bone.body, originPosition: pose.position,
                orientation: pose.orientation
            ).placedShapes()
        }
    }
}

/// The actor whose hit bodies `keyframedShapes` places.
nonisolated public struct HitBodyOwner: Sendable {
    public let key: ReferenceKey
    public let reference: FormID
    public let cell: CellSceneLocation

    public init(key: ReferenceKey, reference: FormID, cell: CellSceneLocation) {
        self.key = key
        self.reference = reference
        self.cell = cell
    }
}
