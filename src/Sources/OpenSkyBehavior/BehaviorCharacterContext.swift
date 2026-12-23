// What a graph needs to know about the character it runs on, and what it hands
// back beyond the pose. The engine sets the context before each update; a test
// leaves it at the defaults, where the character stands at the origin on flat ground.

import Foundation
public import OpenSkyFormatsAnimation
public import simd

/// Answers where the ground is under a point, in model space.
nonisolated public protocol BehaviorGroundProbe {
    /// The ground height at `point`'s x and y, searched from `up` above to `down`
    /// below it. Nil when nothing is there.
    func groundHeight(at point: SIMD3<Float>, up: Float, down: Float) -> Float?

    /// How far along the segment from `start` to `end` a sphere of `radius` first
    /// touches geometry, as a fraction from 0 to 1. Nil when it touches nothing.
    func firstHit(from start: SIMD3<Float>, to end: SIMD3<Float>, radius: Float) -> Float?
}

/// The character's placement in the world, and its ground.
nonisolated public struct BehaviorCharacterContext {
    public var worldPosition: SIMD3<Float>
    public var worldRotation: simd_quatf
    /// The actor's scale: world units per unit of the skeleton.
    public var scale: Float
    public var ground: (any BehaviorGroundProbe)?
    /// Papyrus `Debug.SetFootIK`: off, foot IK leaves the pose as animated.
    public var footIk: Bool
    /// The bones as physics holds them, such as a ragdoll's, in this graph's
    /// skeleton. Nil means the pose the graph showed last.
    var livePose: [HKABonePose]?

    public init(
        worldPosition: SIMD3<Float> = SIMD3(),
        worldRotation: simd_quatf = BehaviorPoseMath.identityRotation,
        scale: Float = 1,
        ground: (any BehaviorGroundProbe)? = nil,
        footIk: Bool = true
    ) {
        self.worldPosition = worldPosition
        self.worldRotation = worldRotation
        self.scale = scale
        self.ground = ground
        self.footIk = footIk
    }

    func modelPoint(fromWorld point: SIMD3<Float>) -> SIMD3<Float> {
        worldRotation.inverse.act(point - worldPosition) / max(scale, .ulpOfOne)
    }

    func worldPoint(fromModel point: SIMD3<Float>) -> SIMD3<Float> {
        worldRotation.act(point * scale) + worldPosition
    }
}

/// The physics hand-offs the last update's modifiers asked for. Nil fields mean
/// no running modifier asked.
nonisolated public struct BehaviorPhysicsRequests: Equatable, Sendable {
    /// `hkbKeyframeBonesModifier`: bones the ragdoll should follow the animation for.
    var keyframedBones: [Int]?
    /// `hkbGetUpModifier`: blend from the ragdoll back to animation over
    /// `duration`, aligning with `groundNormal` over `alignDuration`.
    public var getUp: BehaviorGetUpRequest?
    /// `hkbFootIkControlsModifier`: the foot IK gains, by Havok member name.
    var footIkGains: [String: Float]?

    public init() {}
}

nonisolated public struct BehaviorGetUpRequest: Equatable, Sendable {
    let groundNormal: SIMD3<Float>
    public let duration: Float
    let alignDuration: Float
    let rootBoneIndex: Int
}
