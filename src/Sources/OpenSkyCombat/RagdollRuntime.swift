// Death and ragdoll activation. Order per frame: `noteZeroHealth(_:)` writes
// the death and raises the death events; the graph steps;
// `handleGraphEvents(_:on:)` spawns the bodies on the hand-off; `advance(by:)`
// steps ragdolls and stores rest poses. An actor with no graph hands off at
// once, and the runtime counts those. See docs/skyrim/physics/ragdoll.md.

public import OpenSkyActorsInterface
public import OpenSkyCombatInterface
import OpenSkyFormatsAnimation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
import OpenSkyWorldState
public import simd

/// One actor the runtime can kill and ragdoll.
nonisolated public struct RagdollActor: Sendable {
    public let key: ReferenceKey
    public let cell: CellSceneLocation
    /// The ACHR this ragdoll stands for, for query attribution.
    public let reference: FormID
    /// The ragdoll the actor's skeleton carries.
    public let definition: RagdollDefinition
    /// The skeleton-world matrices the animation currently holds, in the actor's
    /// own space.
    public let animatedBoneMatrices: [float4x4]
    /// Actor space to world space.
    public let actorToWorld: float4x4
    /// How fast the whole actor was moving when it died, so a corpse keeps its
    /// momentum.
    public let velocity: SIMD3<Float>
    /// The killing hit's push on the heaviest body, in Havok impulse units.
    public let impulse: SIMD3<Float>

    public init(
        key: ReferenceKey,
        cell: CellSceneLocation,
        reference: FormID,
        definition: RagdollDefinition,
        animatedBoneMatrices: [float4x4],
        actorToWorld: float4x4,
        velocity: SIMD3<Float> = .zero,
        impulse: SIMD3<Float> = .zero
    ) {
        self.key = key
        self.cell = cell
        self.reference = reference
        self.definition = definition
        self.animatedBoneMatrices = animatedBoneMatrices
        self.actorToWorld = actorToWorld
        self.velocity = velocity
        self.impulse = impulse
    }
}

/// Everything `RagdollRuntime` needs from the session around it.
///
/// One protocol rather than a bag of closures, following the melee precedent:
/// every question below is something the session already knows how to answer,
/// and naming them together is what lets the acceptance tests drive the whole
/// runtime against a fake with no renderer, no window and no game data.
@MainActor
public protocol RagdollWorldSeam: AnyObject {
    /// Everything a ragdoll needs about `key`, or nil when that actor has no
    /// resolvable skeleton right now.
    func ragdollActor(for key: ReferenceKey) -> RagdollActor?

    /// Raises one census-named event on `key`'s graph.
    ///
    /// - Returns: true when a graph declared the name. An actor with no graph
    ///   attached answers false, which is what routes the death down the
    ///   fallback rather than leaving it hanging.
    @discardableResult
    func raiseRagdollEvent(_ name: String, on key: ReferenceKey) -> Bool

    /// The event the death action of `key` picks. Nil for an actor without such an action,
    /// which falls at once.
    func deathEvent(of key: ReferenceKey, isInstant: Bool) -> String?
    /// Whether the graph of `key` still plays the death that `event` started and can reach a
    /// ragdoll state. An actor it does not carry falls at once.
    func carriesFall(of key: ReferenceKey, after event: String) -> Bool
    /// The ragdoll modifiers the graph of `key` ran. Nil uses the runtime's own.
    func ragdollControls(of key: ReferenceKey) -> RagdollGraphControls?

    /// The static world a ragdoll collides with.
    var ragdollStepWorld: DynamicStepWorld { get }

    /// Records one component write, which is what makes a death survive a save.
    func writeDeathState(
        _ state: ActorDeathState,
        for key: ReferenceKey,
        in cell: CellSceneLocation
    )

    /// Reads back what was written, so the runtime never keeps its own copy of
    /// a fact the store owns.
    func deathState(of key: ReferenceKey) -> ActorDeathState?

    /// The kill step: `OnDying(akKiller)` and what comes with it. Called inside the death
    /// latch, so it runs once per death.
    /// - Returns: how many events were queued; 0 without a script VM.
    @discardableResult
    func beginDying(_ key: ReferenceKey, killer: ReferenceKey?, manner: DeathManner) -> Int
    /// The dead moment: the murder report, then `OnDeath(akKiller)`.
    /// - Returns: how many events were queued; 0 without a script VM.
    @discardableResult
    func finishDeath(of key: ReferenceKey, killer: ReferenceKey?) -> Int
    /// Whether a loaded cell holds the body of `key`.
    func hasLoadedBody(_ key: ReferenceKey) -> Bool

    /// The plugin cell of an actor that no loaded cell holds, or nil. Such an actor
    /// dies without a body to fall.
    func unloadedActorHome(of key: ReferenceKey) -> CellSceneLocation?
    /// Ends the movement of an actor in its kill step.
    func haltDying(_ key: ReferenceKey)
    /// An actor that starts to die stores X = its tilt pitch, Y = 0, and Z = its heading
    /// (docs/skyrim/actors/actor-tilt.md#the-stored-angles-of-an-actor).
    func storeDyingAngles(of key: ReferenceKey, in cell: CellSceneLocation)
}

extension RagdollWorldSeam {
    public func deathEvent(of _: ReferenceKey, isInstant: Bool) -> String? {
        isInstant ? RagdollGraphNames.ragdoll : RagdollGraphNames.deathAnim
    }

    public func carriesFall(of _: ReferenceKey, after _: String) -> Bool {
        true
    }

    public func ragdollControls(of _: ReferenceKey) -> RagdollGraphControls? {
        nil
    }

    public func unloadedActorHome(of _: ReferenceKey) -> CellSceneLocation? {
        nil
    }

    public func storeDyingAngles(of _: ReferenceKey, in _: CellSceneLocation) {}

    public func haltDying(_: ReferenceKey) {}
}

nonisolated extension RagdollWorldSeam {
    /// A world with no script layer behind it queues nothing, which is what
    /// every acceptance fake and every synthetic scene genuinely is.
    @discardableResult
    public func beginDying(
        _ key: ReferenceKey, killer: ReferenceKey?, manner: DeathManner
    ) -> Int {
        0
    }

    @discardableResult
    public func finishDeath(of key: ReferenceKey, killer: ReferenceKey?) -> Int {
        0
    }
}

/// An actor between its kill step and its dead moment.
nonisolated struct DyingActor: Equatable, Sendable {
    /// The game setting `fDyingTimer` (docs/skyrim/scripting/papyrus-actor-natives.md).
    static let seconds: Float = 2

    let killer: ReferenceKey?
    var secondsLeft = seconds
}

/// A death clip whose bodies fall once the graph reaches its ragdoll state.
struct DeathClip {
    let event: String
    /// The bones in the world at the last two steps, and the time between them.
    var older: [float4x4] = []
    var newer: [float4x4] = []
    var seconds: Float = 0
}

@MainActor
public final class RagdollRuntime: DeathReporting {
    public internal(set) var world = RagdollWorld()
    /// Deaths whose graph took the death events and is expected to hand off.
    public var pendingHandOffs: Set<ReferenceKey> {
        Set(deathClips.keys)
    }

    private var deathClips: [ReferenceKey: DeathClip] = [:]
    /// Actors whose `OnDeath` still waits for the dying timer.
    var dying: [ReferenceKey: DyingActor] = [:]
    /// How many deaths the graph drove, and how many the fallback had to.
    public private(set) var graphDrivenDeathCount = 0
    public private(set) var fallbackDeathCount = 0
    /// `OnDying` and `OnDeath` events this runtime's deaths queued, counted together.
    /// Zero without a script VM or for a corpse with no scripts.
    public private(set) var deathEventsQueued = 0

    /// The blend the controlling `hkbRigidBodyRagdollControlsModifier` asks for,
    /// published by the behavior evaluator when it runs one. Vanilla's
    /// `DriveRagdollRB` in `0_master.hkx` carries 0.5 seconds; this is the
    /// default a session with no evaluated modifier falls back to, and it is
    /// that same value rather than an invented one.
    public var blendDuration: Float = HKBRigidBodyRagdollControlsModifier.vanillaBlendDuration
    /// The motor an active `hkbPoweredRagdollControlsModifier` asks for; a new
    /// ragdoll takes it at hand-off. Nil spawns ragdolls without one.
    public var motor: RagdollMotor?
    /// The event an active `BSRagdollContactListenerModifier` raises when a ragdoll
    /// begins touching the world. Nil raises nothing.
    public var contactEvent: String?
    public private(set) var contactEventsRaised = 0

    private weak let seam: (any RagdollWorldSeam)?

    public init(seam: any RagdollWorldSeam) {
        self.seam = seam
    }

    // MARK: - Death

    /// The death of an actor that may have lost its head while alive: the cut is kept.
    private static func dying(_ earlier: ActorDeathState?) -> ActorDeathState {
        var state = earlier ?? .justDied
        state.isDead = true
        return state
    }

    /// One actor's health reached zero. Idempotent, so a per-frame sweep can call it.
    /// Every death path arrives here, so `OnDying` and `OnDeath` fire once. `OnDeath` waits
    /// for the dying timer, unless the actor has no loaded body or goes straight to a ragdoll.
    /// - Parameter killer: who caused the death, or nil (the `akKiller` default).
    /// - Returns: true when this call killed the actor.
    @discardableResult
    public func noteZeroHealth(
        of key: ReferenceKey, killer: ReferenceKey?, manner: DeathManner
    ) -> Bool {
        guard let seam, seam.deathState(of: key)?.isDead != true else { return false }
        guard let actor = seam.ragdollActor(for: key) else {
            guard let home = seam.unloadedActorHome(of: key) else { return false }
            seam.writeDeathState(Self.dying(seam.deathState(of: key)), for: key, in: home)
            deathEventsQueued += seam.beginDying(key, killer: killer, manner: manner)
            deathEventsQueued += seam.finishDeath(of: key, killer: killer)
            return true
        }
        seam.haltDying(key)
        seam.storeDyingAngles(of: key, in: actor.cell)
        seam.writeDeathState(Self.dying(seam.deathState(of: key)), for: key, in: actor.cell)
        deathEventsQueued += seam.beginDying(key, killer: killer, manner: manner)
        if manner.contains(.straightToRagdoll) {
            deathEventsQueued += seam.finishDeath(of: key, killer: killer)
        } else {
            dying[key] = DyingActor(killer: killer)
        }
        startFall(of: key, isInstant: manner.contains(.straightToRagdoll))
        return true
    }

    /// Steps the dying timers. A body that unloaded is dead at once, and an actor that was
    /// resurrected never gets its `OnDeath`.
    private func advanceDying(by delta: Float, seam: any RagdollWorldSeam) {
        for key in dying.keys.sorted() {
            guard var actor = dying[key] else { continue }
            guard seam.deathState(of: key)?.isDead == true else {
                dying[key] = nil
                continue
            }
            actor.secondsLeft -= delta
            guard actor.secondsLeft <= 0 || !seam.hasLoadedBody(key) else {
                dying[key] = actor
                continue
            }
            dying[key] = nil
            deathEventsQueued += seam.finishDeath(of: key, killer: actor.killer)
        }
    }

    /// Plays the event of the death action and hands the skeleton to physics on the graph's
    /// cue, or at once without a graph. Writes no death, so the player's own death uses it.
    public func startFall(of key: ReferenceKey, isInstant: Bool = false) {
        guard let seam, !world.isRagdolling(key), deathClips[key] == nil else { return }
        if
            let event = seam.deathEvent(of: key, isInstant: isInstant),
            seam.raiseRagdollEvent(event, on: key)
        {
            graphDrivenDeathCount += 1
            deathClips[key] = DeathClip(event: event)
        } else {
            fallbackDeathCount += 1
            activate(key, instant: false)
        }
    }

    /// Whether `key` reads as dead right now.
    public func isDead(_ key: ReferenceKey) -> Bool {
        seam?.deathState(of: key)?.isDead ?? false
    }

    /// Whether activating `key` should open a container over its corpse rather
    /// than talk to it.
    public func opensAsCorpse(_ key: ReferenceKey) -> Bool {
        isDead(key)
    }

    /// Records that `key`'s corpse has been searched.
    public func noteLooted(_ key: ReferenceKey) {
        guard
            let seam,
            let state = seam.deathState(of: key), state.isDead, !state.wasLooted,
            let actor = seam.ragdollActor(for: key)
        else { return }
        seam.writeDeathState(state.looted, for: key, in: actor.cell)
    }

    // MARK: - Graph events

    /// Advances the ragdoll state by one actor's drained graph events.
    ///
    /// - Returns: true when this frame's events handed the skeleton over.
    @discardableResult
    public func handleGraphEvents(_ names: [String], on key: ReferenceKey) -> Bool {
        var handed = false
        for name in names {
            guard let instant = RagdollGraphNames.handOff(name) else { continue }
            handed = activate(key, instant: instant) || handed
        }
        return handed
    }
}

extension RagdollRuntime {
    /// A script's ball-and-socket link between two ragdolls' bones.
    public func addLink(_ link: PhysicsLink) -> Bool {
        world.addLink(link)
    }

    /// Solves the links from loose bodies to this runtime's ragdoll bones.
    public func solveLinks(to loose: inout DynamicBodyWorld, frameTime: Float) {
        world.solveLinks(to: &loose, frameTime: frameTime)
    }

    /// Whether `end` names a bone body of a live ragdoll.
    public func hasBody(_ end: PhysicsLinkEnd) -> Bool {
        world.hasBody(end)
    }

    public func addPin(_ pin: PhysicsPin) -> Bool {
        world.addPin(pin)
    }

    public func removeConstraints(_ first: PhysicsLinkEnd, _ second: PhysicsLinkEnd) -> Bool {
        world.removeLinks(first, second)
    }

    /// True when `key` simulates as a ragdoll, after starting one for a dead actor
    /// that lies still. A living actor only takes a constraint while it ragdolls.
    public func ragdollsForConstraint(_ key: ReferenceKey) -> Bool {
        world.isRagdolling(key) || (isDead(key) && activate(key, instant: true))
    }

    /// Spawns the bodies for one actor, whatever asked for it: the graph's
    /// hand-off, the fallback, or the readout's dev trigger.
    ///
    /// - Returns: true when a ragdoll now exists for `key`.
    @discardableResult
    public func activate(_ key: ReferenceKey, instant: Bool) -> Bool {
        guard let seam, !world.isRagdolling(key) else { return false }
        let controls = seam.ragdollControls(of: key)
        let blend = controls.map {
            $0.blendDuration ?? HKBRigidBodyRagdollControlsModifier.vanillaBlendDuration
        } ?? blendDuration
        guard
            let actor = seam.ragdollActor(for: key),
            var instance = RagdollInstance(
                definition: actor.definition,
                animatedBoneMatrices: actor.animatedBoneMatrices,
                actorToWorld: actor.actorToWorld,
                blendDuration: instant ? 0 : blend,
                cell: actor.cell,
                actor: actor.reference,
                key: key,
                velocity: actor.velocity
            )
        else { return false }
        instance.motor = controls.map { $0.powered.map(RagdollMotor.init) } ?? motor
        // Bodies that followed a clip have its motion, which the push before it does not change.
        if let clip = deathClips[key], clip.event != RagdollGraphNames.ragdoll, clip.seconds > 0 {
            instance.carryMotion(from: clip.older, to: clip.newer, seconds: clip.seconds)
        } else {
            instance.applyImpulse(actor.impulse)
        }
        world.add(instance, for: key, in: actor.cell)
        deathClips[key] = nil
        return true
    }

    /// Notes how each death clip moves its bones, and drops the actors no clip carries.
    private func advanceDeathClips(by delta: Float, seam: any RagdollWorldSeam) {
        for key in deathClips.keys.sorted() {
            guard var clip = deathClips[key], let actor = seam.ragdollActor(for: key) else {
                deathClips[key] = nil
                continue
            }
            guard seam.carriesFall(of: key, after: clip.event) else {
                activate(key, instant: false)
                continue
            }
            clip.older = clip.newer
            clip.newer = actor.animatedBoneMatrices.map { actor.actorToWorld * $0 }
            clip.seconds = clip.older.isEmpty ? 0 : delta
            deathClips[key] = clip
        }
    }

    /// Gives each ragdoll the motor its graph runs now, and the pose that motor aims at.
    private func driveMotors(seam: any RagdollWorldSeam) {
        for key in world.ragdolls.map(\.key) {
            let controls = seam.ragdollControls(of: key)
            let motor = controls.map { $0.powered.map(RagdollMotor.init) } ?? motor
            let target = motor?.isLimp == false ? seam.ragdollActor(for: key) : nil
            world.drive(key, by: motor, toward: target?.animatedBoneMatrices)
        }
    }

    func restore(
        _ saved: SavedRagdoll, of key: ReferenceKey, near place: SIMD3<Float>, atRest: Bool
    ) {
        world.update(key) { $0.restore(saved, near: place, atRest: atRest) }
    }

    /// Drops every body and death clip of a world that a load replaces.
    func dropRagdolls() {
        world.removeAll()
        deathClips.removeAll()
    }

    /// Starts or wakes the ragdoll of a living `key` and adds `speed` units a second to
    /// each body, away from `source`, by `weight` of its bone.
    /// - Returns: true when `key` now ragdolls.
    @discardableResult
    public func knock(
        _ key: ReferenceKey, awayFrom source: SIMD3<Float>, speed: Float,
        weight: (String) -> Float
    ) -> Bool {
        guard world.isRagdolling(key) || activate(key, instant: false) else { return false }
        return world.update(key) { $0.push(awayFrom: source, speed: speed, weight: weight) }
    }

    /// Sets one body's velocity in a ragdoll, as the grab spring does, and wakes the
    /// ragdoll. False when `key` does not ragdoll or has no such body.
    @discardableResult
    public func steerBody(_ index: Int, of key: ReferenceKey, velocity: SIMD3<Float>) -> Bool {
        var steered = false
        world.update(key) { instance in
            guard instance.bodies.indices.contains(index) else { return }
            instance.wake()
            instance.bodies[index].linearVelocity = velocity
            steered = true
        }
        return steered
    }

    /// Scales the gravity of each body in a ragdoll by `scale`, or by its bone's own in `bones`.
    public func scaleGravity(of key: ReferenceKey, by scale: Float, bones: [String: Float]) {
        world.update(key) { instance in
            for (index, bone) in instance.definition.bones.enumerated()
                where instance.bodies.indices.contains(index)
            {
                instance.bodies[index].gravityScale = bones[bone.boneName] ?? scale
            }
        }
    }

    /// The dev trigger: kills `key` if it is not dead already, then hands off
    /// without waiting for a graph. What the readout's button calls.
    ///
    /// - Returns: true when a ragdoll now exists for `key`.
    @discardableResult
    func trigger(_ key: ReferenceKey) -> Bool {
        guard let seam else { return false }
        if seam.deathState(of: key)?.isDead != true {
            noteZeroHealth(of: key)
        }
        return world.isRagdolling(key) || activate(key, instant: false)
    }

    // MARK: - Stepping

    /// Advances every live ragdoll and persists whatever came to rest.
    public func advance(by frameTime: Float) {
        guard let seam else { return }
        advanceDying(by: max(frameTime, 0), seam: seam)
        advanceDeathClips(by: max(frameTime, 0), seam: seam)
        driveMotors(seam: seam)
        world.advance(by: frameTime, world: seam.ragdollStepWorld)
        for key in world.drainContactStarts() {
            guard let contactEvent, seam.raiseRagdollEvent(contactEvent, on: key) else {
                continue
            }
            contactEventsRaised += 1
        }
        for settled in world.drainSettledTransforms() {
            guard
                let state = seam.deathState(of: settled.key),
                let actor = seam.ragdollActor(for: settled.key)
            else { continue }
            var updated = state
            updated.restingTransform = ReferenceTransformOverride(placement: settled.placement)
            guard updated != state else { continue }
            seam.writeDeathState(updated, for: settled.key, in: actor.cell)
        }
    }

    /// Brings every ragdoll to rest behind a loading screen, but leaves those `skips` names.
    public func settle(skips: (ReferenceKey) -> Bool) {
        guard let seam else { return }
        world.settle(in: seam.ragdollStepWorld, skips: skips)
    }

    /// Suspends and resumes stepping without discarding the corpses, which is
    /// what the readout's freeze control drives.
    var isFrozen: Bool {
        get { world.isFrozen }
        set { world.isFrozen = newValue }
    }

    /// Whether a ragdoll's own bones may touch each other; the readout's
    /// self-collision control drives it.
    var isSelfCollisionEnabled: Bool {
        get { world.isSelfCollisionEnabled }
        set { world.isSelfCollisionEnabled = newValue }
    }

    /// Stops simulating the oldest corpses until at most `limit` remain. The deaths
    /// stay in the store; a trimmed corpse only loses its motion.
    /// - Returns: how many stopped simulating.
    @discardableResult
    public func trim(to limit: Int) -> Int {
        world.trim(to: limit)
    }

    /// Stops simulating one corpse, such as a body the excess-dead rule removed.
    public func removeRagdoll(_ key: ReferenceKey) {
        world.remove(key)
        deathClips[key] = nil
    }

    /// Stops simulating every corpse whose cell left `resident`. The death and its
    /// resting transform stay in the store.
    /// - Returns: how many stopped simulating.
    @discardableResult
    public func retainRagdolls(in resident: Set<CellSceneLocation>) -> Int {
        world.retainCells(resident)
    }

    /// Forgets every live ragdoll and every pending hand-off. The deaths
    /// themselves are the store's and survive.
    public func reset() {
        world.removeAll()
        deathClips.removeAll()
        dying.removeAll()
        graphDrivenDeathCount = 0
        fallbackDeathCount = 0
        deathEventsQueued = 0
        contactEventsRaised = 0
    }
}
