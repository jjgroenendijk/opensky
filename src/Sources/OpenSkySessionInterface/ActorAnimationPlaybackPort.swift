public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
public import simd

/// What the world adapters use of `ActorAnimationPlayback`.
public protocol ActorAnimationPlaybackPort: AnyObject {
    func bendModelBones(_ bones: [String: float4x4])
    /// Puts bones of the actor's own meshes at places in its root frame.
    func hangBones(_ bones: [String: float4x4])
    var armorAddons: [WornArmorAddon] { get }
    var attachments: [ResolvedAttachment] { get }
    var clip: ActorAnimationClip { get }
    var decapitationArmour: FormID? { get }
    func hasBone(named bone: String) -> Bool
    var lagBoneOffsets: [String: Float] { get }
    /// The drawn meshes that a cast of `length` from `start` tests, with the actor at `place`.
    func pickShapes(
        placedBy place: float4x4, from start: SIMD3<Float>, within length: Float
    ) -> [DrawnPickShape]
    /// The drawn pose at `time` in the bone order of `clip.skeleton`.
    func orderedPose(at time: Float) -> [float4x4]?
    /// Where a bone of the rig or a node of the skeleton model is at `time`, in the actor's
    /// root frame.
    func nodeTransform(named name: String, at time: Float) -> float4x4?
    func play(_ clip: ActorAnimationClip, startingAt time: Float, forSeconds seconds: Float)
    func skeletonPose(at time: Float) -> SkeletonPose?
    /// The parent of each bone of `skeletonPose`, -1 at a root.
    var poseParents: [Int] { get }
    /// How far the worn armour pushes the sheathed weapons out.
    var weaponAdjust: Float { get }
    var weaponsDrawn: Bool { get set }
}
