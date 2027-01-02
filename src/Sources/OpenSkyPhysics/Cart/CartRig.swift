// A towed cart as its simulated bodies, pulled by a hitch that follows the horse's spine.
// See docs/skyrim/world/cart-tow-rig.md.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
public import simd

/// The reference a rig stands for, for the collision queries that hit it.
nonisolated public struct CartRigIdentity: Sendable {
    let key: ReferenceKey
    let reference: FormID

    public init(key: ReferenceKey, reference: FormID) {
        self.key = key
        self.reference = reference
    }
}

nonisolated public struct CartRig: Sendable {
    /// The bone of the horse that the helper body follows.
    public static let horseBone = "HorseSpine2"
    /// The world steps 1/60 s at a time, at most 3 steps a frame.
    static let stepTime: Float = 1.0 / 60
    static let maximumFrameTime: Float = 0.05
    /// The ground holds a wheel with its weight and 3.5 times more.
    private static let wheelGravity: Float = 1 + 3.5
    /// The turn a step gives a carriage that leans over, in Havok units.
    private static let uprightImpulse: Float = 500
        * NIFCollisionModel.havokToEngineScale * NIFCollisionModel.havokToEngineScale
    /// The sine of the lean at which the turn starts: 45 degrees.
    private static let maximumLean: Float = 0.707
    /// The hitch line: the bone's Y axis, tilted 10 degrees about its X axis.
    private static let hitchTilt: Float = 10 * .pi / 180
    /// How far the shaft tip slides along the line, either way.
    static let hitchReach: Float = 0.75 * NIFCollisionModel.havokToEngineScale

    let definition: CartRigDefinition
    /// The cart's bodies, then the helper on the horse.
    private(set) var bodies: [DynamicBody]
    private let joints: [RagdollJointDefinition]
    private var scratch = DynamicContactScratch()
    private var carry: Float = 0
    private var spine: float4x4?

    /// The cart standing at the pose of its root, with its parts as the model places them.
    public init(_ definition: CartRigDefinition, as identity: CartRigIdentity, at root: float4x4) {
        self.definition = definition
        let origin = SIMD3(root.columns.3.x, root.columns.3.y, root.columns.3.z)
        let parts = definition.bodies + [Self.helper]
        bodies = parts.map {
            DynamicBody(
                key: identity.key, reference: identity.reference,
                cell: .interior(identity.reference), definition: $0, originPosition: origin,
                orientation: simd_normalize(simd_quatf(root))
            )
        }
        for index in definition.bodies.indices where definition.isWheel(index) {
            bodies[index].gravityScale = Self.wheelGravity
        }
        joints = definition.joints
    }

    /// Moved by the animation, so nothing it holds can move it.
    private static let helper = DynamicBodyDefinition(
        volumes: [.radial(first: .zero, second: .zero, radius: 4)], mass: 1e12
    )

    private var helperIndex: Int {
        definition.bodies.count
    }

    private var hitch: RagdollJointDefinition {
        RagdollJointDefinition(
            bodyA: helperIndex, bodyB: definition.frontBar,
            frameA: RagdollJointFrame(
                pivot: .zero,
                primaryAxis: SIMD3(0, cos(Self.hitchTilt), sin(Self.hitchTilt)),
                secondaryAxis: SIMD3(1, 0, 0)
            ),
            frameB: .pivot(definition.shaftTip), limits: .slide(reach: Self.hitchReach)
        )
    }

    /// One frame. `spine` is the horse's bone in the world now; without it nothing pulls.
    public mutating func advance(by frameTime: Float, spine: float4x4?, world: DynamicStepWorld) {
        guard frameTime.isFinite, frameTime > 0 else { return }
        carry = min(carry + frameTime, Self.maximumFrameTime)
        let steps = Int(carry / Self.stepTime + 0.001)
        guard steps > 0 else { return }
        carry = max(0, carry - Float(steps) * Self.stepTime)
        let start = self.spine ?? spine
        self.spine = spine
        let joints = spine == nil ? joints : joints + [hitch]
        for step in 1 ... steps {
            if let start, let spine {
                moveHelper(from: start, to: spine, share: Float(step) / Float(steps), of: steps)
            }
            keepUpright()
            DynamicBodySolver.step(
                bodies: &bodies, world: world, dt: Self.stepTime, joints: joints,
                scratch: &scratch
            )
        }
    }

    /// The helper stands where it is at the end of the step, with the speed it has there. A
    /// resting body is not integrated, and the joints still read its speed.
    private mutating func moveHelper(
        from start: float4x4, to end: float4x4, share: Float, of steps: Int
    ) {
        let first = SIMD3(start.columns.3.x, start.columns.3.y, start.columns.3.z)
        let last = SIMD3(end.columns.3.x, end.columns.3.y, end.columns.3.z)
        bodies[helperIndex].position = first + (last - first) * share
        bodies[helperIndex].orientation = simd_slerp(
            simd_normalize(simd_quatf(start)), simd_normalize(simd_quatf(end)), share
        )
        bodies[helperIndex].putToRest()
        bodies[helperIndex].linearVelocity = (last - first) / (Float(steps) * Self.stepTime)
    }

    /// Turns a carriage that leans past the limit, or lies on its roof, about its forward axis.
    private mutating func keepUpright() {
        let turn = bodies[definition.carriage].orientation
        let (side, forward, up) = (
            turn.act(SIMD3(1, 0, 0)), turn.act(SIMD3(0, 1, 0)), turn.act(SIMD3(0, 0, 1))
        )
        guard abs(side.z) > Self.maximumLean || up.z < 0 else { return }
        let sense: Float = simd_cross(forward, up).z < 0 ? -1 : 1
        bodies[definition.carriage].applyAngularImpulse(forward * (sense * Self.uprightImpulse))
    }

    /// The cart's root, which takes the carriage's pose after the last step.
    public var root: float4x4 {
        Self.pose(of: bodies[definition.carriage])
    }

    /// Where each part is now, as a move from the place the model gives it, in the root's
    /// frame, by lowercased node name.
    public var partMoves: [String: float4x4] {
        let toRoot = root.inverse
        var moves: [String: float4x4] = [:]
        for index in definition.bodies.indices where index != definition.carriage {
            moves[definition.names[index]] = toRoot * Self.pose(of: bodies[index])
        }
        if let move = shaftsMove {
            moves[CartShafts.nodeName] = toRoot * move
        }
        return moves
    }

    private var shaftsMove: float4x4? {
        definition.shafts.map { shafts in
            let bar = Self.pose(of: bodies[definition.frontBar])
            return spine.map { shafts.move(barMove: bar, spine: $0) } ?? bar
        }
    }

    /// Where the bones of the horse's harness hang now, by name; empty for a model without
    /// shafts.
    public var harnessPlaces: [String: float4x4] {
        guard let shafts = definition.shafts, let move = shaftsMove else { return [:] }
        return CartShafts.harness.mapValues { move * shafts.shafts * MatrixMath.translation($0) }
    }

    /// The cart's collision where its bodies are now.
    public var placedShapes: [StaticCollisionShape] {
        bodies.dropLast().flatMap { $0.placedShapes() }
    }

    private static func pose(of body: DynamicBody) -> float4x4 {
        var pose = float4x4(body.orientation)
        pose.columns.3 = SIMD4(body.originPosition, 1)
        return pose
    }
}
