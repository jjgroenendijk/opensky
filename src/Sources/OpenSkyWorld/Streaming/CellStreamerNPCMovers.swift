// The NPC movement engine of the cell streamer: path starts, the per-frame movers,
// and the rest writes they emit.

import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyNavigation
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension CellNPCMovers {
    /// A move with `staticVia` walks a smoothed curve through those points to `point`,
    /// with full collision and no navmesh path. `walkRunBlend` sets a speed from walk to run.
    /// A fighter's move (`isCombat`) may take the slot of a walker that is not fighting.
    @discardableResult
    public func moveActor(
        _ actor: ReferenceKey, to point: SIMD3<Float>, staticVia: [SIMD3<Float>]? = nil,
        gait: LocomotionGait? = nil, runSlowdown: FollowSettings? = nil,
        walkRunBlend: Float? = nil, targetSpace: NavigationTargetSpace? = nil,
        isCombat: Bool = false,
        endTolerance: Float? = nil,
        goalRadius: PackageGoalRadius? = nil,
        asksFacing: Bool = false, limits: WalkLimits = WalkLimits()
    ) -> NPCMoveCommandResult {
        guard
            let entry = streamer.residents.referenceEntry(key: actor),
            entry.placedActor != nil
        else {
            return .actorNotResident
        }
        guard streamer.npcMovementState.isImmobile?(actor) != true else { return .immobile }
        guard !streamer.actors.isDead(actor) else { return .dead }
        if
            staticVia == nil, runSlowdown == nil, targetSpace == nil, limits.via.isEmpty,
            streamer.actors.npcMovement.repace(
                actor, to: point, gait: gait, walkRunBlend: walkRunBlend
            )
        {
            return .started
        }
        let standing = NPCStandingTransform(movement: streamer.actors.npcMovement)
            .standingTransform(
                of: entry,
                in: streamer.stateSource()
            )
        var query = pathQuery(
            for: actor, from: standing.position, to: point, isCombat: isCombat
        )
        query.targetSpace = targetSpace
        query.asksFacing = asksFacing
        query.add(limits)
        if limits.combat.asksAgain {
            query.combat.oldPath = streamer.actors.npcMovement.pathPoints(of: actor)
        }
        if isCombat, query.startHeading == nil {
            query.startHeading = SIMD2(heading: standing.placement.rotation.z)
        }
        let body = moverBody(actor, scale: standing.scale)
        query.goalRadius = body.goalRadius(goalRadius)
        query.setBody(
            radius: body.halfSize?.x ?? body.capsule.radius, height: body.capsule.height
        )
        query.avoidZones = limits.zones.map { $0.fitted(to: query.capsuleRadius) }
        if staticVia == nil, let zone = streamer.npcMovementState.pathFailures.takeZone(of: actor) {
            query.avoidZones.append(zone)
        }
        let planned = isCombat && staticVia == nil ? combatPath(query, within: endTolerance)
            : plannedPath(query, staticVia: staticVia)
        let path: NavigationPath
        switch planned {
        case let .path(found): path = found
        case let .miss(reason):
            guard staticVia == nil else { return .noPath(reason) }
            noteNoPath(of: actor, for: query, isCombat: isCombat)
            return .noPath(reason)
        }
        var start = moveStart(of: entry, from: standing, body: body, on: (path, query))
        start.followsStaticPath = staticVia != nil
        start.gait = gait
        start.runSlowdown = runSlowdown
        start.walkRunBlend = walkRunBlend
        start.isCombat = isCombat
        start.limits = limits
        return streamer.actors.npcMovement.start(start) ? .started : .ridden
    }

    private func noteNoPath(
        of actor: ReferenceKey, for query: NavigationPathQuery, isCombat: Bool
    ) {
        var failure = NPCPathFailure(
            cause: .noPath, feet: query.start,
            cell: streamer.residents.cellLocation(of: actor), goal: query.target,
            isCombat: isCombat
        )
        failure.targetSpace = query.targetSpace
        notePathOutcome(of: actor, .failed(failure))
    }

    /// The start of a walk on a path, whose query later requests repeat.
    private func moveStart(
        of entry: RuntimeReferenceEntry, from standing: ReferenceTransformOverride,
        body: MoverBody, on route: (path: NavigationPath, query: NavigationPathQuery)
    ) -> NPCMoveStart {
        let query = route.query
        var start = NPCMoveStart(
            actor: entry.key, formID: entry.formID, placement: standing.placement,
            scale: standing.scale, capsule: body.capsule, configuration: body.configuration,
            path: route.path
        )
        start.opensDoors = query.opensDoors
        start.waitsAtLoadDoors = streamer.npcMovementState.doorTripHooks != nil
        start.avoidsRoads = query.avoidsPreferred
        start.water = query.water
        start.doors = query.doors
        start.targetSpace = query.targetSpace
        // A run without a door ends where its own search says.
        start.goal = query.flight == nil ? query.target : route.path.target
        start.goalRadius = query.goalRadius
        start.asksFacing = query.asksFacing
        start.longBody = body.longBody
        start.heightScale = body.heightScale
        start.halfSize = body.halfSize
        start.boxHeight = body.boxHeight
        start.tilt = standing.tilt
        return start
    }

    struct MoverBody {
        var capsule: PlayerCapsule
        var configuration: PlayerMovementConfiguration
        var longBody: LongBodyShape?
        var heightScale: Float
        var halfSize: SIMD2<Float>?
        var boxHeight: Float

        func goalRadius(_ wanted: PackageGoalRadius?) -> Float {
            let units: Float = switch wanted {
            case let .units(radius)?: radius
            case let .bodyRadii(count)?: count * capsule.radius
            case nil: 0
            }
            return units > 0 ? units : NavigationPathQuery.actorGoalRadius
        }
    }

    /// The actor's own character body for the trigger test: its long body, else its capsule.
    func triggerBody(of actor: TriggerActorPose) -> TriggerBody {
        let body = moverBody(actor.key, scale: actor.scale)
        let velocity = streamer.actors.npcMovement.plannedVelocity(of: actor.key)
        if let long = body.longBody {
            return .long(long, feet: actor.feet, yaw: actor.yaw).planning(velocity)
        }
        return .upright(body.capsule, feet: actor.feet).planning(velocity)
    }

    /// The body an actor moves with, at its placed `scale` times its height scale.
    func bodyShape(_ actor: ReferenceKey, scale: Float) -> ActorBodyShape {
        let state = streamer.npcMovementState
        return ActorBodyShape(
            halfExtents: state.bodyHalfExtents?(actor),
            sizing: state.bodySizing?(actor) ?? .creature,
            scale: scale * (state.heightScale?(actor) ?? 1)
        )
    }

    func moverBody(_ actor: ReferenceKey, scale: Float) -> MoverBody {
        let bounds = streamer.npcMovementState.bodyHalfExtents?(actor)
        let height = streamer.npcMovementState.heightScale?(actor) ?? 1
        let size = scale * height
        let shape = bodyShape(actor, scale: scale)
        return MoverBody(
            capsule: shape.capsule,
            configuration: shape.configuration(from: streamer.actors.npcMovementConfiguration),
            longBody: shape.longBody, heightScale: height,
            halfSize: bounds.map { SIMD2($0.x, $0.y) * size },
            boxHeight: bounds.map { 2 * $0.z * size } ?? 128
        )
    }

    func pathQuery(
        for actor: ReferenceKey, from start: SIMD3<Float>, to point: SIMD3<Float>,
        isCombat: Bool = false
    ) -> NavigationPathQuery {
        var query = NavigationPathQuery(
            start: start, target: point, capsuleRadius: PlayerCapsule.standard.radius
        )
        query.opensDoors = streamer.npcMovementState.neverOpensDoors?(actor) != true
        query.avoidsPreferred = streamer.npcMovementState.avoidsRoads?(actor) == true
        query.water = streamer.npcMovementState.water?(actor) ?? .walksAndSwims
        if let walk = streamer.actors.npcMovement.turningWalk(of: actor) {
            query.startHeading = walk.heading
            query.turningRadius = walk.radius
        }
        let doors = streamer.navigationState.graph.pathDoors
        if !doors.isEmpty, let rules = streamer.npcMovementState.doorRules {
            query.doors = rules(actor, doors, isCombat)
        }
        return query
    }

    func advanceNPCMovement(frameTime: Float) {
        bindNPCMovementCallbacks()
        holdingRests {
            NPCDoorFrame(streamer: streamer).advanceTrips(frameTime: frameTime)
            MoverFrame(streamer: streamer).advance(frameTime: frameTime)
            for (actor, outcome) in streamer.actors.npcMovement.takePathOutcomes() {
                notePathOutcome(of: actor, outcome)
            }
        }
        advancePathFallbacks(frameTime: frameTime)
        bakeBuiltRests()
        streamer.actors.onNPCPosesChanged?(streamer.actors.npcMovement.instanceDeltas())
    }

    /// Runs `body`, then delivers the rest writes it emitted, once the runtime holds
    /// its result.
    func holdingRests<T>(_ body: () -> T) -> T {
        streamer.npcMovementState.heldRests = []
        let result = body()
        let rests = streamer.npcMovementState.heldRests ?? []
        streamer.npcMovementState.heldRests = nil
        rests.forEach(deliverRest)
        return result
    }

    /// Called from `noteStateMutation` while a rest write is in progress. The actor
    /// already draws at that pose, so the write rebuilds nothing; a later build of
    /// its cell bakes it in. Returns false when no rest write is in progress.
    func noteNPCRestMutation(sequence: UInt64) -> Bool {
        guard let rest = streamer.npcMovementState.recordingRest else { return false }
        if let cell = streamer.residents.cellLocation(of: rest.actor) {
            streamer.npcMovementState.unbakedRests[rest.actor, default: []].append(NPCUnbakedRest(
                sequence: sequence, placement: rest.transform.placement, drawingCell: cell
            ))
        }
        return true
    }

    /// Moves each actor's draw base to the newest rest its cell's resident build holds.
    private func bakeBuiltRests() {
        for actor in streamer.npcMovementState.unbakedRests.keys.sorted() {
            guard
                var rests = streamer.npcMovementState.unbakedRests[actor],
                let cell = rests.last?.drawingCell,
                let built = residentStateSequence(at: cell),
                let baked = rests.lastIndex(where: { $0.sequence <= built })
            else { continue }
            streamer.actors.npcMovement.bake(actor, at: rests[baked].placement)
            rests.removeSubrange(...baked)
            streamer.npcMovementState.unbakedRests[actor] = rests.isEmpty ? nil : rests
        }
    }

    private func residentStateSequence(at location: CellSceneLocation) -> UInt64? {
        switch location {
        case let .exterior(coordinate):
            return streamer.composition.cells[coordinate]?.stateSequence
        case .interior:
            guard
                let interiorScene = streamer.interiorScene,
                interiorScene.location == location else { return nil }
            return interiorScene.stateSequence
        }
    }

    func navigationCell(at position: SIMD3<Float>) -> CellSceneLocation? {
        streamer.navigation.reconcileNavigation()
        return streamer.navigationState.graph.cell(at: position)
    }

    func deliverRest(_ persistence: NPCMovementPersistence) {
        streamer.npcMovementState.recordingRest = persistence
        streamer.actors.onNPCMovementPersist?(persistence)
        streamer.npcMovementState.recordingRest = nil
        if persistence.reason == .cellHandoff {
            streamer.actors.onNPCCellHandoff?(persistence)
        }
    }

    public func bindNPCMovementCallbacks() {
        streamer.actors.npcMovement.onDrive = { [weak streamer] update in
            streamer?.actors.onNPCLocomotionDrive?(update)
        }
        streamer.actors.npcMovement.onPersist = { [weak streamer] persistence in
            guard let streamer else { return }
            if streamer.npcMovementState.heldRests != nil {
                streamer.npcMovementState.heldRests?.append(persistence)
            } else {
                deliverRest(persistence)
            }
        }
        streamer.actors.npcMovement.onDoorCrossing = { [weak streamer] actor, door in
            streamer?.actors.onNPCDoorCrossing?(actor, door)
        }
        streamer.actors.npcMovement.onLanding = { [weak streamer] actor, landing in
            streamer?.actors.onNPCLanding?(actor, landing)
        }
    }
}

extension CellNPCMovers {
    /// The static curve through `staticVia`, else the navmesh path, else the swim trail.
    func plannedPath(
        _ query: NavigationPathQuery, staticVia: [SIMD3<Float>]?
    ) -> NavigationPathResult {
        let (start, point) = (query.start, query.target)
        if let staticVia {
            return .path(StaticPathCurve.path(through: [start] + staticVia + [point]))
        }
        let result = streamer.navigation.findPath(query)
        guard
            case .miss = result,
            let swim = streamer.npcMovementState.swimBreadcrumbs.trail(from: start, to: point)
        else { return result }
        return .path(.through(swim))
    }
}

extension CellNPCMovers {
    /// One frame of NPC movement over the streamer's collision, navigation, and triggers.
    struct MoverFrame {
        let streamer: CellStreamer

        func advance(frameTime: Float) {
            let lookups = NPCFrameLookups()
            var world = NPCMovementWorld(
                sampleGround: { [weak streamer] position in
                    streamer?.collision.sampleTerrain(at: position)
                },
                collisionQuery: { [weak streamer] bounds in
                    streamer?.collision.characterCollisionCandidates(overlapping: bounds) ?? []
                },
                repath: { [weak streamer] query in
                    streamer?.navigation.findPath(query) ?? .miss(.disconnected)
                },
                cellAt: { [weak streamer] position in
                    streamer?.actors.movers.navigationCell(at: position)
                },
                hasGround: { [weak streamer] position in
                    streamer?.interiorScene != nil || streamer?.collision
                        .sampleTerrain(at: position) != nil
                },
                standingActors: { [weak streamer] in streamer?.actors.npcStandingActors?() ?? [] },
                sampleWater: { [weak streamer] position in
                    streamer?.collision.water(at: position)
                },
                waterPushRace: { [weak streamer] actor in
                    lookups
                        .waterPushRace(actor) { streamer?.actors.npcWaterPushRace?($0) ?? .normal }
                },
                vehicleActors: streamer.npcMovementState.vehicleLinkedActors,
                collisionQueryIgnoringVehicles: { [weak streamer] bounds, own in
                    streamer?.collision
                        .collisionCandidates(overlapping: bounds, ignoringVehicles: own) ?? []
                },
                movementSpeeds: { [weak streamer] actor in
                    lookups.movementSpeeds(actor) {
                        streamer?.npcMovementState.movementSpeeds?($0) ?? ActorMovementSpeeds()
                    }
                }
            )
            world.landHeight = { [weak streamer] in streamer?.collision.landHeight(at: $0) }
            world.viewer = streamer.viewerPosition
            world.viewerForward = streamer.viewerForward
            world.navmeshNormal = { [weak streamer] point in
                streamer?.navigation.groundNormal(under: point)
            }
            world.navmeshAt = { [weak streamer] point in
                streamer?.navigationState.graph.triangle(holding: point)?.navmesh
            }
            world.isPushable = { [weak streamer] actor in
                lookups.isPushable(actor) { streamer?.npcMovementState.isPushable?($0) ?? true }
            }
            world.usesProxyController = { [weak streamer] actor in
                streamer?.npcMovementState.usesProxyController?(actor) ?? false
            }
            addSteering(to: &world)
            let doors = NPCDoorFrame(streamer: streamer)
            world.doors = doors.hooks
            doors.useOrdered()
            streamer.actors.npcMovement.advance(by: frameTime, world: world)
            handOnPushes()
            driftStandingActors(world: world)
            clearVehiclePaths(world: world)
        }

        /// Starts the slide of each standing actor that a cart it has no part in reaches.
        private func clearVehiclePaths(world: NPCMovementWorld) {
            guard !streamer.npcMovementState.vehiclePoses.isEmpty else { return }
            for actor in world.standingActors() where actor.key != .player {
                streamer.actors.clearVehiclePath(of: actor.key)
            }
        }

        /// Starts the slide of each standing actor whose feet are in a current.
        private func driftStandingActors(world: NPCMovementWorld) {
            for actor in world.standingActors() where actor.key != .player {
                let feet = SIMD3(actor.position, actor.span?.lowerBound ?? 0)
                guard
                    let water = world.sampleWater(feet), water.surface > feet.z,
                    water.current != .zero
                else { continue }
                streamer.actors.driftActor(actor.key, world: world)
            }
        }

        /// Gives the player and the standing actors the pushes of this step.
        private func handOnPushes() {
            for push in streamer.actors.npcMovement.takeCharacterPushes() {
                if push.actor == .player {
                    streamer.npcMovementState.onPlayerPushed?(push.velocity)
                } else {
                    streamer.actors.pushActor(push.actor, velocity: push.velocity)
                }
            }
        }

        /// The velocity-obstacle hooks: the race flag behind the game's switch, the player's
        /// detection, and the open navmesh edges.
        private func addSteering(to world: inout NPCMovementWorld) {
            world.usesVelocityObstacles = { [weak streamer] actor in
                guard let state = streamer?.npcMovementState, state.velocityObstaclesEnabled
                else { return false }
                return state.usesVelocityObstacles?(actor) ?? false
            }
            world.detectsPlayer = { [weak streamer] actor in
                streamer?.npcMovementState.detectsPlayer?(actor) ?? true
            }
            world.pathClips = streamer.npcMovementState.pathClips
            world.standingBody = { [weak streamer] actor, feet, scale in
                guard let movers = streamer?.actors.movers else { return nil }
                let body = movers.moverBody(actor, scale: scale)
                return WalkController(
                    cameraPosition: feet + SIMD3(0, 0, body.capsule.eyeHeight),
                    capsule: body.capsule, longBody: body.longBody,
                    configuration: body.configuration
                )
            }
            world.openEdgeChains = { [weak streamer] point, reach, inset in
                streamer?.navigation.openEdgeChains(near: point, reach: reach, inset: inset) ?? []
            }
        }
    }
}

nonisolated extension NavigationPathQuery {
    fileprivate mutating func add(_ limits: WalkLimits) {
        allowsPartial = limits.allowsPartial
        goalFacing = limits.goalFacing
        flight = limits.flight
        via = limits.via
        combat = limits.combat
    }
}
