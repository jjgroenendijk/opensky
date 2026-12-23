// Fixed-clock NPC capsule movement, path following, bounded recovery, and sparse
// persistence.

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyPlayer
import OpenSkyWorldConditionFunctions
public import OpenSkyWorldInterface
public import OpenSkyWorldState
public import simd

public struct NPCMovementWorld {
    public let sampleGround: WalkController.GroundSampler
    public let collisionQuery: WalkController.CollisionQuery
    public let repath: (NavigationPathQuery) -> NavigationPathResult
    public let cellAt: (SIMD3<Float>) -> CellSceneLocation?
    /// False over an exterior cell whose terrain is not loaded, where a walk would fall.
    public var hasGround: (SIMD2<Float>) -> Bool = { _ in true }
    /// The land height an actor that fell under the land is put back on, nil indoors.
    public var landHeight: (SIMD2<Float>) -> Float? = { _ in nil }
    /// Actors that are not walking, such as the player and standing NPCs, that a mover
    /// steers around. Walking actors come from the runtime itself.
    public var standingActors: () -> [NPCNeighbour] = { [] }
    /// Where the camera is. A mover far from it steps less often; nil steps every mover
    /// every frame.
    public var viewer: SIMD3<Float>?
    /// The way the camera looks, a unit vector, to tell whether an actor is in view.
    public var viewerForward: SIMD3<Float>?
    /// The upward normal of the navmesh triangle under a point, nil off the navmesh.
    public var navmeshNormal: (SIMD3<Float>) -> SIMD3<Float>? = { _ in nil }
    /// The water at a point, or nil where there is none.
    public var sampleWater: (SIMD3<Float>) -> WaterReading? = { _ in nil }
    /// The size and movement facts of an actor's race that decide a current's push.
    public var waterPushRace: (ReferenceKey) -> WaterPushRace = { _ in .normal }
    /// The carriers and riders of the vehicle links, each with the FormIDs of its own
    /// carts, and the query they collide with: one without those carts' moving collision.
    public var vehicleActors: [ReferenceKey: Set<UInt32>] = [:]
    public var collisionQueryIgnoringVehicles: VehicleCollisionQuery?

    public typealias VehicleCollisionQuery = (ModelBounds, Set<UInt32>) -> [StaticCollisionShape]
    /// The speeds of the movement type an actor's graph state names; nil keeps the
    /// default type's (docs/skyrim/ai/navigation.md#npc-path-following).
    public var movementSpeeds: (ReferenceKey) -> ActorMovementSpeeds = { _ in
        ActorMovementSpeeds()
    }

    /// False for an actor whose race has `DATA` flag `0x400`, which no character pushes.
    public var isPushable: (ReferenceKey) -> Bool = { _ in true }
    /// True for an actor whose race has `DATA` flag `0x1000000`: it moves on the proxy
    /// controller, whose contacts reach less far.
    public var usesProxyController: (ReferenceKey) -> Bool = { _ in false }
    /// True for an actor that steers by velocity obstacles: its race has flags 2 `0x1`, or
    /// it has no race, and the game's switch for them is on.
    public var usesVelocityObstacles: (ReferenceKey) -> Bool = { _ in false }
    /// True while the actor detects the player, who is an obstacle to it only then.
    public var detectsPlayer: (ReferenceKey) -> Bool = { _ in true }
    /// The chains of open navmesh edges within a reach of a point, moved to the walkable
    /// side by an inset. The walkable side is on the left of each chain.
    public var openEdgeChains: (SIMD3<Float>, _ reach: Float, _ inset: Float)
        -> [[SIMD2<Float>]] = { _, _, _ in [] }
    /// The navmesh whose triangle holds a point, nil off the navmesh.
    public var navmeshAt: (SIMD3<Float>) -> FormID? = { _ in nil }
    /// The doors on a walker's way; nil finds none.
    public var doors: NPCDoorHooks?
    /// The Path Start idles a walker may play instead of a turn in place; nil turns.
    public var startMoves: NPCStartMoveHooks?

    public init(
        sampleGround: @escaping WalkController.GroundSampler,
        collisionQuery: @escaping WalkController.CollisionQuery,
        repath: @escaping (NavigationPathQuery) -> NavigationPathResult,
        cellAt: @escaping (SIMD3<Float>) -> CellSceneLocation?,
        hasGround: @escaping (SIMD2<Float>) -> Bool = { _ in true },
        standingActors: @escaping () -> [NPCNeighbour] = { [] },
        sampleWater: @escaping (SIMD3<Float>) -> WaterReading? = { _ in nil },
        waterPushRace: @escaping (ReferenceKey) -> WaterPushRace = { _ in .normal },
        vehicleActors: [ReferenceKey: Set<UInt32>] = [:],
        collisionQueryIgnoringVehicles: VehicleCollisionQuery? = nil,
        movementSpeeds: @escaping (ReferenceKey) -> ActorMovementSpeeds = { _ in
            ActorMovementSpeeds()
        }
    ) {
        self.sampleGround = sampleGround
        self.collisionQuery = collisionQuery
        self.repath = repath
        self.cellAt = cellAt
        self.hasGround = hasGround
        self.standingActors = standingActors
        self.sampleWater = sampleWater
        self.waterPushRace = waterPushRace
        self.vehicleActors = vehicleActors
        self.collisionQueryIgnoringVehicles = collisionQueryIgnoringVehicles
        self.movementSpeeds = movementSpeeds
    }

    /// A horse is not blocked by the cart it pulls, nor a rider by the cart it sits on.
    func collisionQuery(for actor: ReferenceKey) -> WalkController.CollisionQuery {
        guard let own = vehicleActors[actor], let ignoring = collisionQueryIgnoringVehicles
        else { return collisionQuery }
        return { ignoring($0, own) }
    }

    /// Whether `actor` pulls or rides a cart.
    func towsCart(_ actor: ReferenceKey) -> Bool {
        !(vehicleActors[actor]?.isEmpty ?? true)
    }

    /// The neighbours a cart of `actor` meets: all but those on or pulling the same carts.
    func bodiesBlockingCart(
        of actor: ReferenceKey, among neighbours: [NPCNeighbour]
    ) -> [NPCNeighbour] {
        let own = vehicleActors[actor] ?? []
        return neighbours.filter { neighbour in
            neighbour.key != actor
                && (vehicleActors[neighbour.key] ?? []).isDisjoint(with: own)
        }
    }
}

public struct NPCMovementRuntime {
    /// Named crowd cap. Only actors with an active request own a controller.
    public static let maximumSimultaneousMovers = ActorMovementLimits.maximumSimultaneousMovers
    /// CPU budget for all NPC locomotion at the cap in a 16.67 ms frame. The real-data
    /// measurement checks the drive against it, and the frame ledger reads it.
    static let maximumCPUTimeMillisecondsAtCap: Double = 2

    public var onDrive: ((NPCLocomotionDriveUpdate) -> Void)?
    public var onPersist: ((NPCMovementPersistence) -> Void)?
    public var onDoorCrossing: ((ReferenceKey, FormID) -> Void)?
    /// A walking or pushed actor's fall ended on the ground.
    public var onLanding: ((ReferenceKey, WalkLanding) -> Void)?

    var movers: [ReferenceKey: NPCMover] = [:]
    /// When each mover's banded step is due (`NPCMovementRuntime+Bands.swift`).
    var moverClocks = NPCMoverClocks()
    /// Walks started and stopped per actor, for the readout.
    private var commandCounts: [ReferenceKey: NPCMoveCommandCounts] = [:]
    var parked: [ReferenceKey: NPCParkedMovement] = [:]
    /// Actors turning on the spot. Not counted against the mover
    /// cap: a turn runs no path, no collision sweep and no repath, so the CPU
    /// budget the cap protects does not apply to it.
    private var facings: [ReferenceKey: NPCFacingHold] = [:]
    /// Mounts the player rides. Nothing else moves or turns them.
    var ridden: [ReferenceKey: NPCRiddenHold] = [:]
    /// Standing actors a push slides. A walking actor takes the push on its own mover.
    var slides: [ReferenceKey: NPCKnockbackSlide] = [:]
    /// Pushes this step gave characters that neither walk nor slide, such as the player and
    /// standing actors, for the world to hand on (`takeCharacterPushes`).
    var pendingCharacterPushes: [NPCCharacterPush] = []
    /// How the navmesh walks of this step ended, until `takePathOutcomes` hands them on.
    var pathOutcomes: [(actor: ReferenceKey, outcome: NPCPathOutcome)] = []

    /// Whose door box is tested next, and the doors walkers use before their next update.
    var doorTurns = NPCDoorTurns()
    var doorOrders: [(actor: ReferenceKey, door: FormID)] = []

    /// The turn rate each new mover and turn on the spot gets: `fActorDefaultTurningSpeed`.
    public var turnRate = MovementSpeedSettings.vanilla.defaultTurnRate

    public init() {}

    var activeMoverCount: Int {
        movers.count
    }

    var activeFacingCount: Int {
        facings.count
    }

    /// The walker that is not fighting and stands farthest from `point`, which gives up
    /// its slot to a fighter; nil when every mover fights.
    func walkerYielding(to point: SIMD3<Float>) -> ReferenceKey? {
        movers.filter { !$0.value.isCombat }
            .max { lhs, rhs in
                let left = simd_distance(lhs.value.controller.feetPosition, point)
                let right = simd_distance(rhs.value.controller.feetPosition, point)
                return left == right ? lhs.key > rhs.key : left < right
            }?.key
    }

    /// True when `actor` walks already or a mover slot is free.
    public func hasRoom(for actor: ReferenceKey) -> Bool {
        movers[actor] != nil || movers.count < Self.maximumSimultaneousMovers
    }

    public mutating func start(_ start: NPCMoveStart) -> Bool {
        guard ridden[start.actor] == nil else { return false }
        if !hasRoom(for: start.actor) {
            guard start.isCombat, let walker = walkerYielding(to: start.placement.position)
            else { return false }
            stop(walker)
        }
        commandCounts[start.actor, default: NPCMoveCommandCounts()].starts += 1
        var mover = NPCMover(start: start, drawnPlacement: drawnPlacement(of: start.actor))
        mover.turnRate = turnRate
        if let slide = slides.removeValue(forKey: start.actor) {
            let push = slide.controller.knockback
            mover.controller.knock(SIMD3(push.x, push.y, 0))
        }
        movers[start.actor] = mover
        parked.removeValue(forKey: start.actor)
        // Walking somewhere outranks standing still looking at something: the
        // mover owns the yaw from here, and a hold left behind would fight it.
        facings.removeValue(forKey: start.actor)
        return true
    }

    /// Turns one actor on the spot towards a world point and holds it there.
    ///
    /// Takes the actor's mover away first, for the reason a walk takes a hold
    /// away: one owner of a yaw at a time. A hold that is already running is
    /// re-aimed rather than restarted, so a player circling a speaker mid
    /// conversation is followed smoothly instead of snapping on every update.
    public mutating func face(_ start: NPCFaceStart) {
        guard ridden[start.actor] == nil, slides[start.actor] == nil else { return }
        if var hold = facings[start.actor] {
            hold.aim(at: start.target)
            facings[start.actor] = hold
            return
        }
        let settled = parked[start.actor]?.readout ?? movers[start.actor]?.readout
        let drawn = drawnPlacement(of: start.actor)
        stop(start.actor)
        var hold = NPCFacingHold(
            start: start,
            feetPosition: settled?.feetPosition ?? start.placement.position,
            yaw: settled?.yaw ?? NPCYawMath.yaw(fromHeading: start.placement.rotation.z),
            drawnPlacement: drawn
        )
        hold.turnRate = turnRate
        facings[start.actor] = hold
    }

    /// Releases a hold, parking the actor on the bearing it reached.
    ///
    /// - Returns: true when there was a hold to release.
    @discardableResult
    public mutating func releaseFacing(_ actor: ReferenceKey) -> Bool {
        guard let hold = facings.removeValue(forKey: actor) else { return false }
        parked[actor] = NPCParkedMovement(
            readout: hold.readout, transform: hold.transform, formID: hold.formID,
            scale: hold.scale, drawnPlacement: hold.authoredPlacement
        )
        onPersist?(hold.persistence(reason: .turn))
        return true
    }

    /// Stops one actor where it stands, keeping its pose. Combat's "hold" goes
    /// through the movement authority instead of letting a request expire.
    /// - Returns: true when there was a live mover to stop.
    @discardableResult
    public mutating func stop(_ actor: ReferenceKey) -> Bool {
        moverClocks.remove(actor)
        guard let mover = movers.removeValue(forKey: actor) else { return false }
        commandCounts[actor, default: NPCMoveCommandCounts()].stops += 1
        parked[actor] = NPCParkedMovement(mover, readout: mover.readout(as: .halted))
        onPersist?(mover.persistence(reason: .halt))
        // The same still-drive a mover publishes when it finishes on its own,
        // so the gait clip stops rather than looping on a standing actor.
        onDrive?(NPCMover.WalkReads(owner: mover).stillDrive())
        return true
    }

    public mutating func advance(by frameTime: Float, world: NPCMovementWorld) {
        for key in facings.keys.sorted() {
            guard var hold = facings[key] else { continue }
            let drive = hold.advance(by: frameTime)
            facings[key] = hold
            onDrive?(drive)
        }
        advanceSlides(by: frameTime, world: world)
        let crowd = neighbourSnapshot(world: world)
        let turns = takeDoorTurns(world: world)
        for key in movers.keys.sorted() {
            guard var mover = movers[key] else { continue }
            guard
                let step = moverClocks.step(
                    of: key, mover: &mover, frameTime: frameTime, viewer: world.viewer
                )
            else {
                movers[key] = mover
                continue
            }
            let near = crowd.filter { $0.key != key }
            let outcome = mover.advance(
                by: step, world: world, neighbours: near, testsDoorBox: turns.contains(key)
            )
            publish(outcome.emissions, actor: key)
            noteDoorTest(outcome.emissions.doorTest, by: key)
            if outcome.isFinished {
                notePathOutcome(of: mover)
                parked[key] = NPCParkedMovement(mover, readout: mover.readout)
                movers.removeValue(forKey: key)
                moverClocks.remove(key)
            } else {
                movers[key] = mover
            }
        }
        pushTouchedCharacters(world: world)
    }

    /// Every mover where it stood at the start of this step, and the standing actors the
    /// world names. One snapshot, so the order movers step in does not change who avoids whom.
    func neighbourSnapshot(world: NPCMovementWorld) -> [NPCNeighbour] {
        guard !movers.isEmpty else { return [] }
        return crowd(standing: world.standingActors())
    }

    public mutating func persistForSave() {
        for key in movers.keys.sorted() {
            guard let mover = movers[key] else { continue }
            onPersist?(mover.persistence(reason: .save))
        }
        for key in facings.keys.sorted() {
            guard let hold = facings[key] else { continue }
            onPersist?(hold.persistence(reason: .save))
        }
        for key in ridden.keys.sorted() {
            guard let hold = ridden[key] else { continue }
            onPersist?(hold.persistence(reason: .save))
        }
        for key in slides.keys.sorted() {
            guard let slide = slides[key] else { continue }
            onPersist?(slide.persistence(reason: .save))
        }
    }

    /// A vehicle carried `actor`, so where it got off replaces where it last walked.
    public mutating func rest(_ actor: ReferenceKey, at transform: ReferenceTransformOverride) {
        guard ridden[actor] == nil else { return }
        movers[actor] = nil
        moverClocks.remove(actor)
        facings[actor] = nil
        slides[actor] = nil
        guard let old = parked[actor] else { return }
        let readout = old.readout
        parked[actor] = NPCParkedMovement(
            readout: NPCMovementReadout(
                actor: actor, state: readout.state,
                feetPosition: transform.placement.position,
                yaw: NPCYawMath.yaw(fromHeading: transform.placement.rotation.z),
                waypointIndex: readout.waypointIndex, waypointCount: readout.waypointCount,
                gait: readout.gait, repathCount: readout.repathCount
            ),
            transform: transform, formID: old.formID, scale: old.scale,
            drawnPlacement: old.drawnPlacement
        )
    }

    public func transform(for actor: ReferenceKey) -> ReferenceTransformOverride? {
        ridden[actor]?.transform ?? movers[actor]?.transform ?? slides[actor]?.transform
            ?? facings[actor]?.transform ?? parked[actor]?.transform
    }

    /// Takes `actor` for the player to ride, where it stands now.
    public mutating func takeRidden(_ start: NPCFaceStart) -> NPCRiddenHold {
        let settled = facings[start.actor]?.readout ?? parked[start.actor]?.readout
            ?? movers[start.actor]?.readout
        let drawn = drawnPlacement(of: start.actor) ?? start.drawnPlacement
        stop(start.actor)
        facings[start.actor] = nil
        parked[start.actor] = nil
        slides[start.actor] = nil
        let hold = NPCRiddenHold(
            actor: start.actor, formID: start.formID, placement: drawn, scale: start.scale,
            feetPosition: settled?.feetPosition ?? start.placement.position,
            yaw: settled?.yaw ?? NPCYawMath.yaw(fromHeading: start.placement.rotation.z)
        )
        ridden[start.actor] = hold
        return hold
    }

    /// Parks an actor at `transform`, as root motion moves one that stands still. An actor
    /// that never moved is parked from its authored placement first.
    public mutating func place(_ start: NPCFaceStart, at transform: ReferenceTransformOverride) {
        guard ridden[start.actor] == nil else { return }
        if parked[start.actor] == nil {
            parked[start.actor] = NPCParkedMovement(
                readout: NPCMovementReadout(
                    actor: start.actor, state: .halted, feetPosition: start.placement.position,
                    yaw: NPCYawMath.yaw(fromHeading: start.placement.rotation.z),
                    waypointIndex: 0, waypointCount: 0, gait: .walk, repathCount: 0
                ),
                transform: ReferenceTransformOverride(
                    placement: start.placement,
                    scale: start.scale, tilt: start.tilt
                ),
                formID: start.formID, scale: start.scale,
                drawnPlacement: drawnPlacement(of: start.actor) ?? start.drawnPlacement
            )
        }
        rest(start.actor, at: transform)
    }

    /// Records that `actor`'s cell is now built with it at `placement`, so its draw
    /// delta starts there, whether it is parked, walking or turning.
    public mutating func bake(_ actor: ReferenceKey, at placement: PlacedReference.Placement) {
        parked[actor]?.drawnPlacement = placement
        movers[actor]?.authoredPlacement = placement
        facings[actor]?.authoredPlacement = placement
        ridden[actor]?.authoredPlacement = placement
        slides[actor]?.authoredPlacement = placement
    }

    /// Where the current build draws `actor`, when a mover, hold or rest knows it.
    private func drawnPlacement(of actor: ReferenceKey) -> PlacedReference.Placement? {
        movers[actor]?.authoredPlacement ?? facings[actor]?.authoredPlacement
            ?? ridden[actor]?.authoredPlacement ?? slides[actor]?.authoredPlacement
            ?? parked[actor]?.drawnPlacement
    }

    private func publish(_ emissions: NPCMoverEmissions, actor: ReferenceKey) {
        if let landing = emissions.landing {
            onLanding?(actor, landing)
        }
        if let drive = emissions.drive {
            onDrive?(drive)
        }
        for persistence in emissions.persistence {
            onPersist?(persistence)
        }
        for door in emissions.doors {
            onDoorCrossing?(door.actor, door.reference)
        }
    }
}

extension NPCMovementRuntime {
    public func isSliding(_ actor: ReferenceKey) -> Bool {
        slides[actor] != nil || ridden[actor] != nil
    }

    /// What one actor is turning towards, when it is turning.
    public func facing(for actor: ReferenceKey) -> NPCFacingHold? {
        facings[actor]
    }

    /// The motion of every actor following a path.
    public func motionFacts() -> [ReferenceKey: ReferenceMotionFacts] {
        movers.mapValues(\.motionFacts)
    }

    public func pathAhead(of actor: ReferenceKey) -> (speed: Float, points: [SIMD3<Float>])? {
        movers[actor]?.pathAhead
    }

    public func swimmingActors() -> Set<ReferenceKey> {
        Set(movers.filter(\.value.isSwimming).keys)
    }

    public func isSwimming(_ actor: ReferenceKey) -> Bool {
        movers[actor]?.isSwimming == true
    }

    /// Every walker where it stands, with its long body, then the standing actors that do
    /// not walk.
    public func crowd(standing: [NPCNeighbour]) -> [NPCNeighbour] {
        TouchPushes(owner: self).crowd(standing: standing)
    }

    public func readouts() -> [NPCMovementReadout] {
        let live = movers.values.map(\.readout) + facings.values.map(\.readout)
            + ridden.values.map(\.readout) + slides.values.map(\.readout)
        let held = parked.filter { facings[$0.key] == nil && slides[$0.key] == nil }
            .values.map(\.readout)
        return (live + held).sorted { $0.actor < $1.actor }.map { readout in
            var readout = readout
            readout.commands = commandCounts[readout.actor]
            return readout
        }
    }

    /// A parked actor keeps its delta until a cell build bakes its pose in (`bake`), so
    /// it stays drawn where it stopped and its arrival rebuilds nothing.
    public func instanceDeltas() -> [UInt32: float4x4] {
        let resting = parked.values.map { ($0.formID.rawValue, $0.instanceDelta) }
        let moving = movers.values.map { ($0.formID.rawValue, $0.instanceDelta) }
        let turning = facings.values.map { ($0.formID.rawValue, $0.instanceDelta) }
        let riding = ridden.values.map { ($0.formID.rawValue, $0.instanceDelta) }
        let sliding = slides.values.map { ($0.formID.rawValue, $0.instanceDelta) }
        return Dictionary(resting + moving + turning + riding + sliding) { _, later in later }
    }

    /// Pushes `actor` at `velocity`, units per second. A walking actor takes it on its
    /// mover; a standing one slides. False for a ridden actor.
    @discardableResult
    public mutating func knock(
        _ start: NPCFaceStart, velocity: SIMD3<Float>,
        configuration: PlayerMovementConfiguration
    ) -> Bool {
        let actor = start.actor
        guard ridden[actor] == nil else { return false }
        if var mover = movers[actor] {
            mover.controller.knock(velocity)
            movers[actor] = mover
            return true
        }
        if slides[actor] == nil {
            let settled = facings[actor]?.readout ?? parked[actor]?.readout
            let drawn = drawnPlacement(of: actor)
            facings[actor] = nil
            parked[actor] = nil
            slides[actor] = NPCKnockbackSlide(
                start: start,
                feetPosition: settled?.feetPosition ?? start.placement.position,
                yaw: settled?.yaw ?? NPCYawMath.yaw(fromHeading: start.placement.rotation.z),
                configuration: configuration,
                drawnPlacement: drawn
            )
        }
        slides[actor]?.knock(velocity)
        return true
    }

    /// Gives `actor` another character's push for `CharacterPush.seconds`: a walking actor on
    /// its mover, a standing one through a short slide. False for a ridden actor.
    @discardableResult
    public mutating func push(
        _ start: NPCFaceStart, velocity: SIMD2<Float>,
        configuration: PlayerMovementConfiguration
    ) -> Bool {
        guard knock(start, velocity: .zero, configuration: configuration) else { return false }
        movers[start.actor]?.controller.takeCharacterPush(velocity)
        slides[start.actor]?.takeCharacterPush(velocity)
        return true
    }

    /// A slide that faded parks where it stopped, as a finished walk does.
    private mutating func advanceSlides(by frameTime: Float, world: NPCMovementWorld) {
        for key in slides.keys.sorted() {
            guard var slide = slides[key] else { continue }
            let settled = slide.advance(by: frameTime, world: world)
            if let landing = slide.takeLanding() {
                onLanding?(key, landing)
            }
            guard settled else {
                slides[key] = slide
                continue
            }
            slides[key] = nil
            parked[key] = NPCParkedMovement(
                readout: slide.readout(as: .halted), transform: slide.transform,
                formID: slide.formID,
                scale: slide.scale, drawnPlacement: slide.authoredPlacement
            )
            onPersist?(slide.persistence(reason: .halt))
        }
    }
}

struct NPCParkedMovement {
    let readout: NPCMovementReadout
    let transform: ReferenceTransformOverride
    let formID: FormID
    let scale: Float
    /// Where the current cell build draws the actor.
    var drawnPlacement: PlacedReference.Placement

    init(
        readout: NPCMovementReadout,
        transform: ReferenceTransformOverride,
        formID: FormID,
        scale: Float,
        drawnPlacement: PlacedReference.Placement
    ) {
        self.readout = readout
        self.transform = transform
        self.formID = formID
        self.scale = scale
        self.drawnPlacement = drawnPlacement
    }

    init(_ mover: NPCMover, readout: NPCMovementReadout) {
        self.init(
            readout: readout, transform: mover.transform, formID: mover.formID,
            scale: mover.scale, drawnPlacement: mover.authoredPlacement
        )
    }

    var instanceDelta: float4x4 {
        NPCDrawDelta.from(drawn: drawnPlacement, to: transform, scale: scale)
    }
}

extension NPCMovementRuntime {
    public func isWalking(_ actor: ReferenceKey) -> Bool {
        movers[actor] != nil
    }

    /// The point `actor`'s walk heads for now, or nil when it does not walk.
    public func pathPoint(of actor: ReferenceKey) -> SIMD3<Float>? {
        guard let mover = movers[actor] else { return nil }
        let points = mover.path.waypoints
        return points.indices.contains(mover.waypointIndex) ? points[mover.waypointIndex]
            : mover.path.target
    }
}
