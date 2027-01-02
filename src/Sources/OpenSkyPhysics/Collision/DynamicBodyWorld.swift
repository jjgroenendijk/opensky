// The runtime registry of simulated rigid bodies. A body exists while its
// current exterior cell is resident. When a body sleeps, its pose goes to the
// `.transform` component, which the save and the next cell build use. Bodies are
// kept sorted by `ReferenceKey`, so trajectories do not depend on hashing.
// See docs/skyrim/physics/dynamic-bodies.md.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import simd

/// A body a cell build produced, before the runtime gives it a pose.
nonisolated public struct DynamicBodyPlacement: Sendable {
    public let key: ReferenceKey
    public let reference: FormID
    public var definition: DynamicBodyDefinition
    /// The reference's own origin, from its placement or its transform
    /// override.
    public let originPosition: SIMD3<Float>
    public let orientation: simd_quatf
    /// Which body of an object with joints this is; nil for an object that is one body.
    public var part: DynamicBodyPart?
    /// The joints of the object, on its first body, which name bodies by part index.
    public var joints: [RagdollJointDefinition] = []

    public init(
        key: ReferenceKey,
        reference: FormID,
        definition: DynamicBodyDefinition,
        originPosition: SIMD3<Float>,
        orientation: simd_quatf
    ) {
        self.key = key
        self.reference = reference
        self.definition = definition
        self.originPosition = originPosition
        self.orientation = orientation
    }
}

/// Counts for one refresh of the physics readout.
nonisolated public struct DynamicBodyStatsSnapshot: Equatable, Sendable {
    public var bodyCount = 0
    public var activeBodyCount = 0
    public var sleepingBodyCount = 0
    public var contactCount = 0
    public var substepCount = 0
    public var recoveredBodyCount = 0
    /// True while stepping is suspended by the readout's freeze control.
    public var isFrozen = false

    public init(
        bodyCount: Int = 0,
        activeBodyCount: Int = 0,
        sleepingBodyCount: Int = 0,
        contactCount: Int = 0,
        substepCount: Int = 0,
        recoveredBodyCount: Int = 0,
        isFrozen: Bool = false
    ) {
        self.bodyCount = bodyCount
        self.activeBodyCount = activeBodyCount
        self.sleepingBodyCount = sleepingBodyCount
        self.contactCount = contactCount
        self.substepCount = substepCount
        self.recoveredBodyCount = recoveredBodyCount
        self.isFrozen = isFrozen
    }
}

nonisolated extension DynamicBody {
    init(_ placement: DynamicBodyPlacement, in location: CellSceneLocation) {
        self.init(
            key: placement.key, reference: placement.reference, cell: location,
            definition: placement.definition, originPosition: placement.originPosition,
            orientation: placement.orientation
        )
        become(placement.part)
    }

    mutating func become(_ part: DynamicBodyPart?) {
        self.part = part
        if isAnchor {
            putToRest()
        }
    }

    /// The reference is drawn and saved where this body is.
    var movesReference: Bool {
        part?.movesReference ?? true
    }

    /// By reference, and the bodies of one object by part.
    static func isOrderedBefore(_ first: DynamicBody, _ second: DynamicBody) -> Bool {
        first.key == second.key
            ? (first.part?.index ?? 0) < (second.part?.index ?? 0) : first.key < second.key
    }
}

nonisolated public struct SettledDynamicBodyTransform: Sendable {
    public let key: ReferenceKey
    public let placement: PlacedReference.Placement
    public let placingCell: CellSceneLocation
}

nonisolated public struct DynamicBodyWorld: Sendable {
    /// Bodies in ascending `ReferenceKey` order — the solver's iteration order.
    public internal(set) var bodies: [DynamicBody] = []
    /// Bodies held at a fixed point, as scripts add them.
    public internal(set) var pins: [PhysicsPin] = []
    /// Two loose bodies held together.
    public internal(set) var links: [PhysicsLink] = []
    /// A loose body (`first`) held to a ragdoll bone (`second`).
    public internal(set) var ragdollLinks: [PhysicsLink] = []
    /// Pose each body was placed at, for the readout's reset action.
    private(set) var placedPoses: [
        ReferenceKey: (position: SIMD3<Float>, orientation: simd_quatf)
    ] = [:]
    /// Resting poses observed since the last drain, for persistence.
    private var settled: [ReferenceKey: PlacedReference.Placement] = [:]
    /// Sleep state as of the last step, so a body is only recorded the step it
    /// falls asleep rather than on every step it stays asleep.
    var wasSleeping: Set<ReferenceKey> = []
    private var accumulatedTime: Float = 0
    /// How many debris bodies were ever added, which numbers the next one.
    var debrisTotal: UInt64 = 0
    var contactScratch = DynamicContactScratch()
    /// The joints of each object that has them, by number. A broken joint is gone.
    var props: [ReferenceKey: [Int: RagdollJointDefinition]] = [:]
    /// `props` as the solver has them now.
    var propJoints = PropJoints()
    var stepsSinceBreakTest = 0
    /// The objects with several bodies that physics moved, whose parts a save keeps.
    public internal(set) var movedObjects: Set<ReferenceKey> = []
    /// The objects with several bodies that all rest.
    var restingObjects: Set<ReferenceKey> = []
    /// `CellScene.stateSequence` of the scene whose placements are installed,
    /// per cell. A rebuilt cell arrives with a fresh sequence and so hands its
    /// placements over again; an unchanged one is skipped. Kept here rather than
    /// on the streamer because it describes what this registry holds.
    public private(set) var installedCells: [CellSceneLocation: UInt64] = [:]
    /// Capsule bottom at the previous shove, for deriving the player's velocity
    /// from how far it walked. Nil before the first walk-mode frame.
    public var lastPushFeetPosition: SIMD3<Float>?
    /// The body that got the largest shove in the player's last step, which a witness may
    /// comment on.
    public internal(set) var lastPushed: ReferenceKey?
    public var isFrozen = false
    /// What is left to do for the bodies behind a loading screen; nil after it.
    public internal(set) var arrival: BodyArrival?
    public internal(set) var lastStats = DynamicStepStats()

    // MARK: - Lifecycle

    /// Replaces the bodies of one cell, which is what a cell build or rebuild
    /// does. A body already registered under the same key keeps its live pose
    /// and velocity: a rebuild triggered by an unrelated runtime-state write
    /// must not teleport a crate back to where the plugin put it.
    public mutating func setCell(
        _ location: CellSceneLocation,
        placements: [DynamicBodyPlacement],
        sequence: UInt64 = 0
    ) {
        installedCells[location] = sequence
        var retained = bodies.filter { $0.placingCell != location || $0.isDebris }
        let known = Set(bodies.map(\.key))
        for placement in placements {
            // The placed pose is refreshed whether or not the body is new. It
            // is what this build *drew* the reference at, so a rebuild that
            // bakes a settled pose into the scene has to move the reset target
            // and the render delta with it, or the object would be drawn twice
            // displaced by the distance it had already fallen.
            placedPoses[placement.key] = (
                position: placement.originPosition, orientation: placement.orientation
            )
            if
                let existing = bodies.first(where: {
                    $0.key == placement.key && $0.part == placement.part
                })
            {
                retained.append(existing)
                continue
            }
            retained.append(DynamicBody(placement, in: location))
        }
        bodies = retained.sorted(by: DynamicBody.isOrderedBefore)
        takeJoints(of: placements, known: known)
        rebinExteriorBodies()
    }

    /// Drops every body currently occupying a departing cell. A body that was
    /// placed there but crossed into a resident neighbour keeps simulating.
    public mutating func removeCell(_ location: CellSceneLocation) {
        defer { dropLostJoints() }
        let departing = bodies.filter { $0.occupiedCell == location }
        for body in departing {
            placedPoses.removeValue(forKey: body.key)
            wasSleeping.remove(body.key)
        }
        bodies.removeAll { $0.occupiedCell == location }
        installedCells.removeValue(forKey: location)
    }

    /// Retires bodies that crossed beyond the resident composition. Unlike
    /// `removeCell`, this also covers an occupied cell that was never loaded and
    /// therefore never appears in `installedCells`.
    public mutating func retainBodies(occupying resident: Set<CellSceneLocation>) {
        defer { dropLostJoints() }
        let departing = bodies.filter { !resident.contains($0.occupiedCell) }
        for body in departing {
            placedPoses.removeValue(forKey: body.key)
            wasSleeping.remove(body.key)
        }
        bodies.removeAll { !resident.contains($0.occupiedCell) }
    }

    /// Registers one body outside a cell build — the path a dropped inventory
    /// item takes, which has a spawn state but no placed reference yet.
    mutating func add(_ placement: DynamicBodyPlacement, in location: CellSceneLocation) {
        bodies.removeAll { $0.key == placement.key }
        bodies.append(DynamicBody(placement, in: location))
        placedPoses[placement.key] = (
            position: placement.originPosition, orientation: placement.orientation
        )
        bodies.sort { $0.key < $1.key }
        rebinExteriorBodies()
    }

    /// Drops one body, so the next build of its cell places the reference afresh.
    public mutating func remove(_ key: ReferenceKey) {
        bodies.removeAll { $0.key == key }
        pins.removeAll { $0.end.reference == key }
        props.removeValue(forKey: key)
        movedObjects.remove(key)
        restingObjects.remove(key)
        placedPoses.removeValue(forKey: key)
        settled.removeValue(forKey: key)
        wasSleeping.remove(key)
    }

    /// Forces bodies to sleep in place until at most `limit` are awake, in ascending
    /// `ReferenceKey` order. A slept body keeps and persists its pose.
    /// - Returns: how many were put to sleep.
    @discardableResult
    public mutating func sleepExcessBodies(over limit: Int) -> Int {
        let awake = bodies.indices.filter { !bodies[$0].isSleeping }
        let excess = awake.count - max(0, limit)
        guard excess > 0 else { return 0 }
        for index in awake.prefix(excess) {
            bodies[index].putToRest()
        }
        return excess
    }

    /// Returns every body to its placed pose, at rest and awake.
    mutating func reset() {
        for index in bodies.indices {
            guard let pose = placedPoses[bodies[index].key] else { continue }
            let part = bodies[index].part
            bodies[index] = DynamicBody(
                key: bodies[index].key,
                reference: bodies[index].reference,
                cell: bodies[index].placingCell,
                definition: bodies[index].definition,
                originPosition: pose.position,
                orientation: pose.orientation
            )
            bodies[index].become(part)
        }
        wasSleeping.removeAll()
        settled.removeAll()
        accumulatedTime = 0
        lastStats = DynamicStepStats()
        rebinExteriorBodies()
    }

    // MARK: - Stepping

    /// Advances the simulation by one frame's worth of time, in whole fixed
    /// steps of `PhysicsStep.fixedTimeStep`. Leftover time carries forward,
    /// and a frame longer than `PhysicsStep.maximumFrameTime` contributes
    /// only that much, exactly as the player capsule's clock does.
    @discardableResult
    public mutating func advance(by frameTime: Float, world: DynamicStepWorld) -> DynamicStepStats {
        beginPinFrame(frameTime)
        guard !isFrozen, !bodies.isEmpty else {
            lastStats = DynamicStepStats(
                activeBodyCount: activeBodyCount,
                sleepingBodyCount: sleepingBodyCount
            )
            return lastStats
        }
        accumulatedTime += min(max(frameTime, 0), PhysicsStep.maximumFrameTime)
        var stats = DynamicStepStats()
        prepareSteps()
        while accumulatedTime + Float.ulpOfOne >= PhysicsStep.fixedTimeStep {
            accumulatedTime -= PhysicsStep.fixedTimeStep
            stats = step(in: world, timeLeft: accumulatedTime)
        }
        recordSettled()
        noteMovedObjects()
        lastStats = stats
        return stats
    }

    mutating func prepareSteps() {
        contactScratch.links = linkedPairs()
        prepareJoints()
    }

    /// One fixed step. `timeLeft` is what the frame still has to run after it.
    mutating func step(in world: DynamicStepWorld, timeLeft: Float) -> DynamicStepStats {
        let stats = DynamicBodySolver.step(
            bodies: &bodies, world: world, dt: PhysicsStep.fixedTimeStep,
            joints: propJoints.joints, selfCollision: nil, scratch: &contactScratch
        )
        breakOverloadedJoints()
        holdPins(dt: PhysicsStep.fixedTimeStep, timeLeft: timeLeft)
        rebinExteriorBodies()
        return stats
    }

    /// Updates exterior ownership inside the fixed-step loop. `bodies` is
    /// already in `ReferenceKey` order, so a boundary crossing cannot make
    /// lifecycle or draw ownership depend on dictionary iteration.
    private mutating func rebinExteriorBodies() {
        for index in bodies.indices {
            guard case .exterior = bodies[index].occupiedCell else { continue }
            // An object with joints is in the cell of its first body.
            if let part = bodies[index].part, part.index > 0, index > 0 {
                bodies[index].occupiedCell = bodies[index - 1].occupiedCell
                continue
            }
            bodies[index].occupiedCell = .exterior(
                CellCoordinate(containing: bodies[index].originPosition)
            )
        }
    }

    /// Records the resting transform of every body that fell asleep since the
    /// last step, and forgets bodies that woke back up. A body asleep where its
    /// build drew it records nothing, because that write would only rebuild its cell.
    mutating func recordSettled() {
        for body in bodies where !body.isDebris && body.movesReference {
            guard body.isSleeping else {
                wasSleeping.remove(body.key)
                continue
            }
            guard wasSleeping.insert(body.key).inserted else { continue }
            if
                let placed = placedPoses[body.key],
                body.instanceDelta(
                    fromPlacedPosition: placed.position, orientation: placed.orientation
                ) == nil
            {
                continue
            }
            settled[body.key] = PlacedReference.Placement(
                position: body.originPosition,
                rotation: MatrixMath.eulerAngles(of: body.orientation)
            )
        }
    }

    /// Hands over the resting transforms recorded since the last call, so the
    /// caller can write them to `WorldStateStore` under the `.transform`
    /// component. Ordered by key, because a journal has to be reproducible.
    public mutating func drainSettledTransforms() -> [SettledDynamicBodyTransform] {
        let drained = settled.sorted { $0.key < $1.key }
            .compactMap { key, placement in
                bodies.first(where: { $0.key == key }).map {
                    SettledDynamicBodyTransform(
                        key: key, placement: placement, placingCell: $0.placingCell
                    )
                }
            }
        settled.removeAll()
        return drained
    }

    // MARK: - Queries

    /// Every body's shapes at their current pose, for the collision query the
    /// player capsule and the interaction ray run. Bodies are visited in key
    /// order so the candidate list is stable.
    public func placedShapes(overlapping bounds: ModelBounds) -> [StaticCollisionShape] {
        bodies.filter { $0.worldBounds.overlaps(bounds) }
            .flatMap { $0.placedShapes() }
            .filter { $0.bounds.overlaps(bounds) }
    }

    /// Where every moved body is now, relative to where its cell build drew it,
    /// keyed by REFR. Unmoved bodies are absent. Rebuilt per frame; it is cheap.
    public var instanceDeltas: [UInt32: float4x4] {
        var deltas: [UInt32: float4x4] = [:]
        for body in bodies where body.movesReference {
            guard
                let placed = placedPoses[body.key],
                let delta = body.instanceDelta(
                    fromPlacedPosition: placed.position, orientation: placed.orientation
                ) else { continue }
            deltas[body.reference.rawValue] = delta
        }
        return deltas
    }

    /// Current exterior draw owner by REFR FormID. The placing cell remains
    /// separate so persistence can rebuild the authoritative reference later.
    public var exteriorDrawOwnership: [UInt32: CellCoordinate] {
        var ownership: [UInt32: CellCoordinate] = [:]
        for body in bodies where !body.isDebris {
            guard case let .exterior(coordinate) = body.occupiedCell else { continue }
            ownership[body.reference.rawValue] = coordinate
        }
        return ownership
    }

    public func body(for key: ReferenceKey) -> DynamicBody? {
        bodies.first { $0.key == key }
    }

    /// Applies an impulse to one body, waking it.
    public mutating func applyImpulse(
        _ impulse: SIMD3<Float>,
        at point: SIMD3<Float>,
        to key: ReferenceKey,
        angularScale: Float = 1,
        angular: SIMD3<Float> = .zero
    ) {
        guard let index = nearestBody(of: key, to: point) else { return }
        bodies[index].applyImpulse(impulse, at: point, angularScale: angularScale)
        bodies[index].applyAngularImpulse(angular)
    }

    /// How much of the player's momentum a shove transfers before the game's factor.
    /// With the clutter factor of 2 it passes on 0.35 of the stride; more makes light
    /// clutter fly.
    public static let pushEfficiency: Float = 0.175

    public init() {}
}

nonisolated extension DynamicBodyWorld {
    public var bodyCount: Int {
        bodies.count(where: { !$0.isAnchor })
    }

    public var activeBodyCount: Int {
        bodies.count(where: { !$0.isSleeping })
    }

    public var sleepingBodyCount: Int {
        bodies.count(where: { $0.isSleeping && !$0.isAnchor })
    }

    public var statsSnapshot: DynamicBodyStatsSnapshot {
        DynamicBodyStatsSnapshot(
            bodyCount: bodyCount,
            activeBodyCount: activeBodyCount,
            sleepingBodyCount: sleepingBodyCount,
            contactCount: lastStats.contactCount,
            substepCount: lastStats.substepCount,
            recoveredBodyCount: lastStats.recoveredBodyCount,
            isFrozen: isFrozen
        )
    }
}
