public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
public import simd

/// What the world adapters use of `ActorAnimationPlayback`.
public protocol ActorAnimationPlaybackPort: AnyObject {
    var armorAddons: [WornArmorAddon] { get }
    var clip: ActorAnimationClip { get }
    var decapitationArmour: FormID? { get }
    func hasBone(named bone: String) -> Bool
    var lagBoneOffsets: [String: Float] { get }
    /// The drawn meshes that a cast of `length` from `start` tests, with the actor at `place`.
    func pickShapes(
        placedBy place: float4x4, from start: SIMD3<Float>, within length: Float
    ) -> [DrawnPickShape]
    func play(_ clip: ActorAnimationClip, startingAt time: Float, forSeconds seconds: Float)
    func skeletonPose(at time: Float) -> SkeletonPose?
    /// The parent of each bone of `skeletonPose`, -1 at a root.
    var poseParents: [Int] { get }
    var weaponsDrawn: Bool { get set }
}
