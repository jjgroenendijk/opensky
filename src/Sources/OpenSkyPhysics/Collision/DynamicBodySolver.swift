// Fixed-step rigid-body solver on `PhysicsStep.fixedTimeStep` (1/120 s). Per step:
// gravity and damping, then substeps short enough to stop tunneling. Each substep
// integrates, solves contacts with sequential impulses, and pushes penetration out of
// positions (a velocity bias never lets a body sleep). Quiet bodies sleep. Fixed order
// and iteration counts make it bit-deterministic. See docs/engine/dynamic-bodies.md.

public import OpenSkyFormatsCore
import simd

/// What one step needs from the world outside the body set.
nonisolated public struct DynamicStepWorld {
    /// Static broadphase, normally `CellSceneComposition.collisionCandidates`.
    public let staticCandidates: (ModelBounds) -> [StaticCollisionShape]
    /// Engine units per second squared, Z-up. Defaults to the same constant the
    /// player capsule falls under.
    public var gravity = SIMD3<Float>(0, 0, -PhysicsStep.gravity)
    /// Nil where nothing floats, as on a ragdoll.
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
    /// Sleep thresholds and the step count under them. The angular one is per body: the
    /// spin at which the collider's outer point moves at `sleepLinearSpeed`, because one
    /// constant suits neither a cup nor a table.
    static let sleepLinearSpeed: Float = 6
    /// Ceiling on the derived angular threshold, so a body with an implausibly
    /// small collider is not allowed to sleep while visibly spinning.
    static let maximumSleepAngularSpeed: Float = 0.7
    static let sleepStepCount = 60

    /// The spin at which the farthest point of `body`'s collider moves at
    /// `sleepLinearSpeed`.
    static func sleepAngularSpeed(of body: DynamicBody) -> Float {
        let radius = body.definition.boundingRadius
        guard radius > Float.ulpOfOne else { return maximumSleepAngularSpeed }
        return min(sleepLinearSpeed / radius, maximumSleepAngularSpeed)
    }

    /// Advances every body one fixed step. Non-empty `joints` means one ragdoll: the joint
    /// solver runs after contacts in each substep. Bones touch only where `selfCollision`
    /// allows, because overlapping vanilla capsules made corpses jitter. Default: none.
    @discardableResult
    public static func step(
        bodies: inout [DynamicBody],
        world: DynamicStepWorld,
        dt: Float,
        joints: [RagdollJointDefinition] = [],
        selfCollision: RagdollSelfCollision = .disabled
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
        selfCollision: RagdollSelfCollision = .disabled,
        scratch: inout DynamicContactScratch
    ) -> DynamicStepStats {
        var stats = DynamicStepStats()
        guard dt > 0, dt.isFinite, !bodies.isEmpty else {
            stats.sleepingBodyCount = bodies.count(where: \.isSleeping)
            return stats
        }
        for index in bodies.indices where !bodies[index].isSleeping {
            integrateVelocity(&bodies[index], world: world, dt: dt)
        }
        let substeps = substepCount(bodies: bodies, dt: dt)
        stats.substepCount = substeps
        let substepTime = dt / Float(substeps)
        let isRagdoll = !joints.isEmpty
        scratch.staticShapes = DynamicStaticShapes(bodyCount: bodies.count)
        for index in bodies.indices where !bodies[index].isSleeping {
            bodies[index].touches.removeAll(keepingCapacity: true)
        }
        for _ in 0 ..< substeps {
            for index in bodies.indices where !bodies[index].isSleeping {
                integratePose(&bodies[index], dt: substepTime, stats: &stats)
            }
            let contacts = gatherContacts(
                bodies: bodies,
                world: world,
                scratch: &scratch,
                dt: dt,
                selfCollision: isRagdoll ? selfCollision : nil
            )
            for contact in contacts {
                bodies[contact.body].lastSurface = DynamicSurfaceTouch(
                    material: contact.surfaceMaterial, point: contact.point
                )
                recordTouch(contact, bodies: &bodies)
            }
            stats.contactCount = max(stats.contactCount, contacts.count)
            stats.pairContactCount = max(
                stats.pairContactCount, contacts.count(where: { $0.other != nil })
            )
            // A ragdoll whose every bone is asleep is not solved at all. Its
            // joints are as satisfied as they are going to get, nothing is
            // moving them, and running the pass anyway both costs a settled
            // corpse solver time forever and reports its sub-degree residual to
            // the readout as work still outstanding.
            if isRagdoll, bodies.contains(where: { !$0.isSleeping }) {
                stats.jointViolationCount = resolveRagdoll(
                    contacts: contacts,
                    joints: joints,
                    bodies: &bodies,
                    dt: substepTime
                )
            } else {
                resolve(contacts: contacts, bodies: &bodies)
            }
        }
        if isRagdoll {
            updateIslandSleep(&bodies, dt: dt)
        } else {
            for index in bodies.indices {
                updateSleep(&bodies[index])
            }
        }
        stats.sleepingBodyCount = bodies.count(where: \.isSleeping)
        stats.activeBodyCount = bodies.count - stats.sleepingBodyCount
        return stats
    }

    // MARK: - Integration

    private static func integrateVelocity(
        _ body: inout DynamicBody,
        world: DynamicStepWorld,
        dt: Float
    ) {
        let definition = body.definition
        let gravity = world.gravity * definition.gravityFactor
        body.linearVelocity += gravity * dt
        if let water = world.water, let immersion = water.immersion(of: body) {
            WaterBuoyancy.apply(to: &body, immersion: immersion, gravity: gravity, dt: dt)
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
            selfCollision?.admits(first, second) ?? true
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

    // MARK: - Sleep

    /// A quiet step counts toward sleep and a busy step counts back down, instead of a
    /// reset. Resting bodies on triangle soup twitch, so a reset kept them awake forever
    /// and unsaved.
    private static func updateSleep(_ body: inout DynamicBody) {
        guard !body.isSleeping else { return }
        guard isQuiet(body) else {
            body.restingSteps = max(0, body.restingSteps - 1)
            return
        }
        body.restingSteps += 1
        guard body.restingSteps >= sleepStepCount else { return }
        body.isSleeping = true
        body.linearVelocity = .zero
        body.angularVelocity = .zero
    }

    private static func isQuiet(_ body: DynamicBody) -> Bool {
        simd_length(body.linearVelocity) <= sleepLinearSpeed
            && simd_length(body.angularVelocity) <= sleepAngularSpeed(of: body)
    }

    /// The bones of one ragdoll sleep and wake together, as one island of joined bodies: a
    /// lone sleeping bone is a fixed anchor its neighbours pull against. All bones share one
    /// quiet window, because joints and floor keep each bone's speed high while the pose
    /// stays put, and per-bone windows that restart at different steps never end together.
    private static func updateIslandSleep(_ bodies: inout [DynamicBody], dt: Float) {
        if bodies.contains(where: { !$0.isSleeping }) {
            for index in bodies.indices where bodies[index].isSleeping {
                bodies[index].wake()
            }
        }
        guard bodies.contains(where: { !$0.isSleeping }) else { return }
        let window = dt * Float(sleepStepCount)
        let quiet = bodies.allSatisfy { body in
            body.restAnchor.map { $0.isNear(body, within: window) } ?? false
        }
        for index in bodies.indices {
            if quiet {
                bodies[index].restingSteps += 1
            } else {
                bodies[index].restAnchor = BodyPose(bodies[index])
                bodies[index].restingSteps = 0
            }
        }
        guard bodies.allSatisfy({ $0.restingSteps >= sleepStepCount }) else { return }
        for index in bodies.indices {
            bodies[index].isSleeping = true
            bodies[index].linearVelocity = .zero
            bodies[index].angularVelocity = .zero
        }
    }
}

/// A body's pose at one moment.
nonisolated struct BodyPose: Equatable {
    let position: SIMD3<Float>
    let orientation: simd_quatf

    init(_ body: DynamicBody) {
        position = body.position
        orientation = body.orientation
    }

    /// Whether `body` moved and turned less since this pose than the sleep speeds allow
    /// over `seconds`.
    func isNear(_ body: DynamicBody, within seconds: Float) -> Bool {
        let distance = simd_length(body.position - position)
        let turn = (body.orientation * orientation.inverse).normalized
        let angle = 2 * acos(min(1, abs(turn.real)))
        return distance <= DynamicBodySolver.sleepLinearSpeed * seconds
            && angle <= DynamicBodySolver.sleepAngularSpeed(of: body) * seconds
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
            - (other?.velocity(at: contact.point) ?? .zero)
        let speed = max(0, -simd_dot(relative, contact.normal))
        if let other, let otherIndex = contact.other {
            note(.body(other.key), speed: speed, on: &bodies[contact.body])
            note(.body(body.key), speed: speed, on: &bodies[otherIndex])
        } else if let reference = contact.shapeReference {
            note(.shape(reference), speed: speed, on: &bodies[contact.body])
        }
    }

    private static func note(
        _ struck: DynamicBodyTouch.Struck, speed: Float, on body: inout DynamicBody
    ) {
        if let index = body.touches.firstIndex(where: { $0.struck == struck }) {
            body.touches[index].speed = max(body.touches[index].speed, speed)
        } else {
            body.touches.append(DynamicBodyTouch(struck: struck, speed: speed))
        }
    }
}
