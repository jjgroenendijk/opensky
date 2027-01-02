// Fixed-step rigid-body solver on `PhysicsStep.fixedTimeStep` (1/120 s). Per step:
// gravity and damping, then substeps short enough to stop tunneling. Each substep solves
// contacts with sequential impulses, moves the poses, and pushes penetration out of
// positions (a velocity bias never lets a body sleep). Still bodies sleep. Fixed order
// and iteration counts make it bit-deterministic. See docs/skyrim/physics/dynamic-bodies.md.

public import OpenSkyFormatsCore
import simd

/// What one step needs from the world outside the body set.
nonisolated public struct DynamicStepWorld {
    /// Static broadphase, normally `CellSceneComposition.collisionCandidates`.
    public let staticCandidates: (ModelBounds) -> [StaticCollisionShape]
    /// Engine units per second squared, Z-up. Defaults to the same constant the
    /// player capsule falls under.
    public var gravity = SIMD3<Float>(0, 0, -PhysicsStep.gravity)
    /// Nil where nothing floats.
    public var water: DynamicWaterWorld?

    public init(
        staticCandidates: @escaping (ModelBounds) -> [StaticCollisionShape] = { _ in [] },
        gravity: SIMD3<Float> = SIMD3(0, 0, -PhysicsStep.gravity),
        water: DynamicWaterWorld? = nil
    ) {
        self.staticCandidates = staticCandidates
        self.gravity = gravity
        self.water = water
    }
}

/// What one step did, for the readout and the perf gate.
nonisolated public struct DynamicStepStats: Equatable, Sendable {
    public var activeBodyCount = 0
    public var sleepingBodyCount = 0
    public var contactCount = 0
    /// Contacts between two dynamic bodies. On a ragdoll that is bone against bone,
    /// filtered by self-collision.
    public var pairContactCount = 0
    public var substepCount = 0
    /// Bodies whose integrated pose came back non-finite and were reset. Always
    /// zero on well-formed input; a non-zero value is a bug, not a tolerance.
    var recoveredBodyCount = 0
    /// Joint limits still violated after the last iteration of the last substep. Zero
    /// means converged; the readout shows it and the stability gate bounds it.
    public var jointViolationCount = 0
}

nonisolated public enum DynamicBodySolver: Sendable {
    /// Solver iterations per substep. Four is enough for a stack of a handful of
    /// clutter items to settle without visible sink at 120 Hz.
    public static let iterationCount = 4
    /// Ceiling on substeps per step, so an absurd velocity costs bounded time.
    /// Motion beyond what these substeps cover is discarded — see the header.
    static let maximumSubstepCount = 8
    /// Penetration left unresolved, in engine units. Resolving to exactly zero
    /// makes resting contacts flicker in and out.
    static let penetrationSlop: Float = 0.5
    /// Fraction of the remaining penetration pushed out of the positions per
    /// substep. Below one so a deep recovery is spread over several substeps
    /// rather than snapping.
    static let correctionRate: Float = 0.4
    /// Ceiling on how far one substep may move a body to recover penetration,
    /// in engine units. Vanilla authors clutter *inside* the shelf it stands on,
    /// so a body's first contacts are routinely tens of units deep; without a
    /// ceiling the recovery reads as a launch and the body leaves the world.
    static let maximumCorrectionDistance: Float = 1.5
    /// Below this closing speed a contact is treated as resting and gets no
    /// bounce, whatever the body's restitution. Engine units per second.
    static let restitutionThreshold: Float = 120

    /// Advances every body one fixed step. Joints are solved after the contacts in each
    /// substep. The bones of a ragdoll touch only where `selfCollision` allows, because
    /// overlapping vanilla capsules made corpses jitter. Nil: each body meets the others by
    /// its collision group.
    @discardableResult
    public static func step(
        bodies: inout [DynamicBody],
        world: DynamicStepWorld,
        dt: Float,
        joints: [RagdollJointDefinition] = [],
        selfCollision: RagdollSelfCollision? = .disabled
    ) -> DynamicStepStats {
        var scratch = DynamicContactScratch()
        return step(
            bodies: &bodies, world: world, dt: dt, joints: joints,
            selfCollision: selfCollision, scratch: &scratch
        )
    }

    /// `step` with contact buffers the caller keeps, so a world stepped every
    /// frame allocates them once.
    @discardableResult
    public static func step(
        bodies: inout [DynamicBody],
        world: DynamicStepWorld,
        dt: Float,
        joints: [RagdollJointDefinition] = [],
        selfCollision: RagdollSelfCollision? = .disabled,
        scratch: inout DynamicContactScratch
    ) -> DynamicStepStats {
        var stats = DynamicStepStats()
        guard dt > 0, dt.isFinite, !bodies.isEmpty else {
            stats.sleepingBodyCount = bodies.count(where: \.isSleeping)
            return stats
        }
        let jointed = Set(joints.flatMap { [$0.bodyA, $0.bodyB] })
        for index in bodies.indices where !bodies[index].isSleeping {
            integrateVelocity(
                &bodies[index], world: world, hasJoints: jointed.contains(index), dt: dt
            )
        }
        let substeps = substepCount(bodies: bodies, dt: dt)
        stats.substepCount = substeps
        let substepTime = dt / Float(substeps)
        scratch.staticShapes = DynamicStaticShapes(bodyCount: bodies.count)
        forgetTouches(&bodies)
        if scratch.joints.joints.count != joints.count {
            scratch.joints = RagdollConstraintSolver.VelocityState(joints: joints)
        }
        // A fixed body connects nothing, so the signs of one wall rest on their own.
        var ties = joints.map { ($0.bodyA, $0.bodyB) }
            .filter { !bodies[$0.0].isAnchor && !bodies[$0.1].isAnchor } + scratch.links
        for _ in 0 ..< substeps {
            let contacts = gatherContacts(
                bodies: bodies,
                world: world,
                scratch: &scratch,
                dt: dt,
                selfCollision: joints.isEmpty ? nil : selfCollision
            )
            for contact in contacts {
                bodies[contact.body].lastSurface = DynamicSurfaceTouch(
                    material: contact.surfaceMaterial, point: contact.point
                )
                recordTouch(contact, bodies: &bodies)
            }
            ties += contacts.compactMap { contact in contact.other.map { (contact.body, $0) } }
            stats.contactCount = max(stats.contactCount, contacts.count)
            stats.pairContactCount = max(
                stats.pairContactCount, contacts.count(where: { $0.other != nil })
            )
            // A ragdoll whose every bone is asleep is not solved at all. Its
            // joints are as satisfied as they are going to get, nothing is
            // moving them, and running the pass anyway both costs a settled
            // corpse solver time forever and reports its sub-degree residual to
            // the readout as work still outstanding.
            let solvesJoints = jointed.contains { !bodies[$0].isSleeping }
            if solvesJoints {
                stats.jointViolationCount = resolveRagdoll(
                    contacts: contacts,
                    joints: &scratch.joints,
                    bodies: &bodies,
                    dt: substepTime
                )
            } else {
                resolve(contacts: contacts, bodies: &bodies, dt: substepTime)
            }
            movePoses(&bodies, joints: solvesJoints ? joints : [], dt: substepTime, stats: &stats)
            // Contacts last: the joints can push a bone back into the floor.
            correctPositions(contacts: contacts, bodies: &bodies)
        }
        updateRest(&bodies, ties: ties, dt: dt)
        stats.sleepingBodyCount = bodies.count(where: \.isSleeping)
        stats.activeBodyCount = bodies.count - stats.sleepingBodyCount
        return stats
    }

    private static func forgetTouches(_ bodies: inout [DynamicBody]) {
        for index in bodies.indices where !bodies[index].isSleeping {
            bodies[index].touches.removeAll(keepingCapacity: true)
            bodies[index].hasContacts = false
        }
    }

    // MARK: - Integration

    /// Runs after the solve: the speed gravity adds must not sink a resting body.
    private static func movePoses(
        _ bodies: inout [DynamicBody], joints: [RagdollJointDefinition], dt: Float,
        stats: inout DynamicStepStats
    ) {
        for index in bodies.indices where !bodies[index].isSleeping {
            integratePose(&bodies[index], dt: dt, stats: &stats)
        }
        if !joints.isEmpty {
            RagdollConstraintSolver.correctPoses(joints: joints, bodies: &bodies)
        }
    }

    private static func integrateVelocity(
        _ body: inout DynamicBody,
        world: DynamicStepWorld,
        hasJoints: Bool,
        dt: Float
    ) {
        let definition = body.definition
        let gravity = world.gravity * definition.gravityFactor * body.gravityScale
        let verticalSpeed = body.linearVelocity.z
        body.linearVelocity += gravity * dt
        if let water = world.water, let immersion = water.immersion(of: body) {
            let step = WaterBodyStep(
                gravity: gravity, verticalSpeed: verticalSpeed,
                isFree: !hasJoints && !body.hasContacts
            )
            WaterBuoyancy.apply(to: &body, immersion: immersion, step: step, dt: dt)
        }
        body.linearVelocity *= max(0, 1 - definition.linearDamping * dt)
        body.angularVelocity *= max(0, 1 - definition.angularDamping * dt)
        body.linearVelocity = body.linearVelocity.clampedLength(definition.maximumLinearSpeed)
        body.angularVelocity = body.angularVelocity.clampedLength(definition.maximumAngularSpeed)
    }

    private static func integratePose(
        _ body: inout DynamicBody,
        dt: Float,
        stats: inout DynamicStepStats
    ) {
        let previousPosition = body.position
        let previousOrientation = body.orientation
        body.position += body.linearVelocity * dt
        let spin = simd_quatf(
            real: 0,
            imag: body.angularVelocity * 0.5 * dt
        ) * body.orientation
        body.orientation = simd_quatf(
            vector: simd_normalize(body.orientation.vector + spin.vector)
        )
        guard body.position.isFiniteVector, body.orientation.vector.isFiniteVector4 else {
            body.position = previousPosition
            body.orientation = previousOrientation
            body.linearVelocity = .zero
            body.angularVelocity = .zero
            stats.recoveredBodyCount += 1
            return
        }
    }

    private static func substepCount(bodies: [DynamicBody], dt: Float) -> Int {
        var required = 1
        for body in bodies where !body.isSleeping {
            let travel = simd_length(body.linearVelocity) * dt
            let allowed = body.substepDistance
            guard allowed > 0, travel > allowed else { continue }
            required = max(required, Int((travel / allowed).rounded(.up)))
        }
        return min(max(required, 1), maximumSubstepCount)
    }

    // MARK: - Contacts

    /// `selfCollision` is nil for ordinary clutter, where every pair of bodies
    /// may touch, and the admitted set for a ragdoll, where most may not.
    private static func gatherContacts(
        bodies: [DynamicBody],
        world: DynamicStepWorld,
        scratch: inout DynamicContactScratch,
        dt: Float,
        selfCollision: RagdollSelfCollision? = nil
    ) -> [DynamicContact] {
        let pairs = DynamicBodyBroadPhase.candidatePairs(bodies) { first, second in
            selfCollision?.admits(first, second) ?? bodies[first].meets(bodies[second])
        }
        var contacts: [DynamicContact] = []
        for index in bodies.indices where !bodies[index].isSleeping {
            let body = bodies[index]
            let shapes = scratch.staticShapes.candidates(
                for: body, index: index, world: world, dt: dt
            )
            scratch.appendStaticContacts(
                of: DynamicPairBody(body: body, index: index),
                samples: body.contactSamples(),
                shapes: shapes,
                into: &contacts
            )
        }
        for (first, second) in pairs {
            contacts += DynamicBodyContacts.pairContacts(
                first: DynamicPairBody(body: bodies[first], index: first),
                second: DynamicPairBody(body: bodies[second], index: second)
            )
        }
        return contacts
    }
}

nonisolated extension DynamicBody {
    /// How far a body may move in one substep before a wall could be crossed
    /// without ever being sampled: half the collision margin plus a fraction of
    /// the body's own size, so a large crate substeps less often than a coin.
    var substepDistance: Float {
        max(DynamicBody.contactMargin, definition.boundingRadius * 0.5)
    }
}

nonisolated extension SIMD3 where Scalar == Float {
    /// This vector shortened to `limit` when longer; zero when not finite.
    public func clampedLength(_ limit: Float) -> SIMD3<Float> {
        guard isFiniteVector else { return .zero }
        let length = simd_length(self)
        return length > limit && length > Float.ulpOfOne ? self / length * limit : self
    }
}

nonisolated extension SIMD4 where Scalar == Float {
    public var isFiniteVector4: Bool {
        x.isFinite && y.isFinite && z.isFinite && w.isFinite
    }
}

nonisolated extension DynamicBodySolver {
    /// Notes the contact on both bodies it joins, with the speed they meet at along its
    /// normal before the solver separates them. The game tests damage on such an event.
    static func recordTouch(_ contact: DynamicContact, bodies: inout [DynamicBody]) {
        let body = bodies[contact.body]
        let other = contact.other.map { bodies[$0] }
        let relative = body.velocity(at: contact.point)
            - (other?.velocity(at: contact.point)
                ?? contact.surfaceMotion?.velocity(at: contact.point) ?? .zero)
        let speed = max(0, -simd_dot(relative, contact.normal))
        bodies[contact.body].hasContacts = true
        if let other = contact.other {
            bodies[other].hasContacts = true
        }
        if let other, let otherIndex = contact.other {
            note(.body(other.key), part: other.part?.index, speed: speed, on: &bodies[contact.body])
            note(.body(body.key), part: body.part?.index, speed: speed, on: &bodies[otherIndex])
        } else if let reference = contact.shapeReference {
            note(.shape(reference), speed: speed, on: &bodies[contact.body])
        }
    }

    private static func note(
        _ struck: DynamicBodyTouch.Struck, part: Int? = nil, speed: Float,
        on body: inout DynamicBody
    ) {
        if
            let index = body.touches
                .firstIndex(where: { $0.struck == struck && $0.part == part })
        {
            body.touches[index].speed = max(body.touches[index].speed, speed)
        } else {
            body.touches.append(DynamicBodyTouch(struck: struck, speed: speed, part: part))
        }
    }
}

nonisolated extension DynamicBody {
    /// Steps a body that no `DynamicBodyWorld` holds, alone, in whole fixed steps. `carry`
    /// keeps the time left over for the next frame.
    public mutating func advance(
        by frameTime: Float, carry: inout Float, world: DynamicStepWorld
    ) {
        guard frameTime.isFinite else { return }
        carry += min(max(frameTime, 0), PhysicsStep.maximumFrameTime)
        var bodies = [self]
        while carry + Float.ulpOfOne >= PhysicsStep.fixedTimeStep {
            DynamicBodySolver.step(bodies: &bodies, world: world, dt: PhysicsStep.fixedTimeStep)
            carry -= PhysicsStep.fixedTimeStep
        }
        self = bodies[0]
    }
}
