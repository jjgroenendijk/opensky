// A simulated body held at a fixed world point, as a script constraint to a body
// that does not move: a rope's joint helper, or a peg's dummy node. The point acts as
// a body too heavy to move, so the ragdoll joint solver can hold it
// (docs/skyrim/physics/ragdoll-solver.md, "Script links").

public import OpenSkyFormatsESM
import simd

/// One end of a script constraint: a reference, a node of its 3D, and a pivot in
/// that node's body space, in engine units.
nonisolated public struct PhysicsLinkEnd: Equatable, Sendable {
    public let reference: ReferenceKey
    public let node: String
    public let offset: SIMD3<Float>

    public init(reference: ReferenceKey, node: String, offset: SIMD3<Float> = .zero) {
        self.reference = reference
        self.node = node
        self.offset = offset
    }

    func names(_ other: PhysicsLinkEnd) -> Bool {
        reference == other.reference && node.lowercased() == other.node.lowercased()
    }

    static func pair(
        _ first: PhysicsLinkEnd, _ second: PhysicsLinkEnd, is one: PhysicsLinkEnd,
        _ other: PhysicsLinkEnd
    ) -> Bool {
        (first.names(one) && second.names(other)) || (first.names(other) && second.names(one))
    }
}

/// `end` held at `point`. `partner` is the fixed body's own end, kept so a script
/// can remove the constraint by naming both bodies.
nonisolated public struct PhysicsPin: Equatable, Sendable {
    public let end: PhysicsLinkEnd
    public let partner: PhysicsLinkEnd
    public let point: SIMD3<Float>
    /// Where the point was a frame ago. A carrier, such as a dragon's foot, moves it by
    /// adding the pin again each frame.
    private var lastPoint: SIMD3<Float>
    private var velocity = SIMD3<Float>.zero

    public init(end: PhysicsLinkEnd, partner: PhysicsLinkEnd, point: SIMD3<Float>) {
        self.end = end
        self.partner = partner
        self.point = point
        lastPoint = point
    }

    func joins(_ one: PhysicsLinkEnd, _ other: PhysicsLinkEnd) -> Bool {
        PhysicsLinkEnd.pair(end, partner, is: one, other)
    }

    /// This pin as the next place of the one in `pins` between the same two bodies.
    func following(_ pins: [PhysicsPin]) -> PhysicsPin {
        guard let old = pins.first(where: { $0.joins(end, partner) }) else { return self }
        var moved = self
        moved.lastPoint = old.lastPoint
        return moved
    }

    /// Starts a frame of `frameTime` seconds: the point covers its way during the frame.
    mutating func beginFrame(_ frameTime: Float) {
        guard frameTime > 0 else { return }
        velocity = (point - lastPoint) / min(frameTime, PhysicsStep.maximumFrameTime)
        lastPoint = point
    }

    private static let anchor = DynamicBodyDefinition(
        volumes: [.radial(first: .zero, second: .zero, radius: 1)], mass: 1e12
    )

    /// One substep of holding `bodies[index]` at the point, together with the `joints`
    /// between the bodies. `timeLeft` is the part of the frame after this substep.
    func hold(
        _ index: Int, of bodies: inout [DynamicBody], joints: [RagdollJointDefinition] = [],
        timeLeft: Float
    ) {
        let body = bodies[index]
        var anchor = DynamicBody(
            key: body.key, reference: body.reference, cell: body.placingCell,
            definition: Self.anchor, originPosition: point - velocity * max(timeLeft, 0),
            orientation: .identityRotation
        )
        anchor.linearVelocity = velocity
        bodies.append(anchor)
        RagdollConstraintSolver.solve(
            joints: joints + [RagdollJointDefinition(
                bodyA: index, bodyB: bodies.count - 1,
                frameA: RagdollJointFrame.pivot(end.offset - body.definition.centerOfMass),
                frameB: RagdollJointFrame.identity, limits: .point
            )],
            bodies: &bodies, dt: PhysicsStep.fixedTimeStep, appliesFriction: false
        )
        bodies.removeLast()
    }
}

nonisolated extension RagdollJointFrame {
    /// A ball-and-socket end: only the pivot matters.
    static func pivot(_ pivot: SIMD3<Float>) -> RagdollJointFrame {
        RagdollJointFrame(
            pivot: pivot, primaryAxis: identity.primaryAxis, secondaryAxis: identity.secondaryAxis
        )
    }
}
