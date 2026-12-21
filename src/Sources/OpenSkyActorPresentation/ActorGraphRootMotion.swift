// When a graph's root motion moves an actor: only while the graph sets
// `bAnimationDriven`, as for an attack, an idle, or a turn in place. Walk and run states
// leave it false, so the mover's speed moves the actor. See docs/skyrim/animation/actor-graphs.md.

import OpenSkyBehavior
import OpenSkyWorldInterface
import simd

/// One graph step's root travel in the world: a move on the ground and a heading turn.
nonisolated public struct ActorRootMotionStep: Equatable, Sendable {
    public let displacement: SIMD2<Float>
    /// Added to the placement's `angleZ`, clockwise from north.
    public let headingTurn: Float
    /// The X and Y turns of the root, which a paired clip adds to the tilt pitch and roll.
    public var tiltTurn: SIMD2<Float> = .zero

    public init(displacement: SIMD2<Float>, headingTurn: Float, tiltTurn: SIMD2<Float> = .zero) {
        self.displacement = displacement
        self.headingTurn = headingTurn
        self.tiltTurn = tiltTurn
    }
}

nonisolated enum ActorGraphRootMotion {
    static let animationDriven = "bAnimationDriven"
    static let allowRotation = "bAllowRotation"

    /// The step a graph's root motion makes, or nil while the mover drives the actor.
    /// With `bAllowRotation` the controller keeps the heading, so only the travel applies.
    static func step(
        _ motion: BehaviorRootMotion?, variables: (String) -> Bool, heading: Float, scale: Float
    ) -> ActorRootMotionStep? {
        guard let motion, motion.isExtracted, variables(animationDriven) else { return nil }
        let forward = SIMD2(sin(heading), cos(heading))
        let right = SIMD2(cos(heading), -sin(heading))
        let local = SIMD2(motion.translation.x, motion.translation.y) * scale
        let turn = variables(allowRotation) ? 0 : -yaw(of: motion.rotation)
        let step = ActorRootMotionStep(
            displacement: forward * local.y + right * local.x, headingTurn: turn,
            tiltTurn: tiltTurn(of: motion.rotation)
        )
        let still = step.displacement == .zero && step.headingTurn == 0
        return still && step.tiltTurn == .zero ? nil : step
    }

    /// The whole root travel of one update in the world, the vertical part included,
    /// whatever drives the actor.
    static func travel(
        _ motion: BehaviorRootMotion?, heading: Float, scale: Float
    ) -> GraphRootTravel {
        guard let motion, motion.isExtracted else { return .zero }
        let forward = SIMD2(sin(heading), cos(heading))
        let right = SIMD2(cos(heading), -sin(heading))
        let local = motion.translation * scale
        let flat = forward * local.y + right * local.x
        return GraphRootTravel(
            displacement: SIMD3(flat, local.z), yawTurn: yaw(of: motion.rotation)
        )
    }

    /// The turns about X and Y of a rotation split into angles X, then Y, then Z.
    static func tiltTurn(of rotation: simd_quatf) -> SIMD2<Float> {
        let quaternion = rotation.vector
        let (x, y, z, w) = (quaternion.x, quaternion.y, quaternion.z, quaternion.w)
        let pitch = atan2(2 * (w * x + y * z), 1 - 2 * (x * x + y * y))
        let roll = asin(min(max(2 * (w * y - z * x), -1), 1))
        return SIMD2(pitch, roll)
    }

    /// The counter-clockwise turn about +Z a rotation makes.
    static func yaw(of rotation: simd_quatf) -> Float {
        let quaternion = rotation.vector
        return atan2(
            2 * (quaternion.w * quaternion.z + quaternion.x * quaternion.y),
            1 - 2 * (quaternion.y * quaternion.y + quaternion.z * quaternion.z)
        )
    }
}

extension ActorGraphCoordinator {
    func applyRootMotion(
        _ motion: BehaviorRootMotion?, of instance: BehaviorGraphInstance,
        to candidate: ActorGraphCandidate
    ) {
        guard
            let step = ActorGraphRootMotion.step(
                motion,
                variables: { (instance.variable(named: $0)?.realValue ?? 0) != 0 },
                heading: candidate.rotationZ, scale: candidate.scale
            )
        else { return }
        world?.applyRootMotion(step, to: candidate.key)
    }
}
