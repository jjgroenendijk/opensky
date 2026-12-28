// Failed paths of the loaded actors: the count at one spot, the zone the next request avoids,
// and the move along a fallback path. See docs/skyrim/ai/failed-paths.md.

public import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyNavigation
import OpenSkyPhysics
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What the streamer keeps of failed paths between frames. A class, because a hook can read
/// the streamer's movement state while a state is set.
final class NPCPathFailureLedger {
    /// Nil without a session: the counts then live only here.
    var hooks: NPCPathFallbackHooks?
    private var counts: [ReferenceKey: PathFailureState] = [:]
    var zones: [ReferenceKey: NavigationAvoidZone] = [:]
    /// The waiting moves with their running clocks. The kept states get the clock at a save.
    private(set) var moves: [ReferenceKey: PathFallbackMove] = [:]
    /// The actors with a kept state, true once the actor was loaded.
    private(set) var tracked: [ReferenceKey: Bool] = [:]

    /// The actor in dialogue with the player.
    var talker: ReferenceKey? {
        hooks?.talker()
    }

    func failures(of actor: ReferenceKey) -> PathFailureState? {
        hooks.map { $0.failures(actor) } ?? counts[actor]
    }

    func set(
        _ state: PathFailureState?, of actor: ReferenceKey, in cell: CellSceneLocation?
    ) {
        counts[actor] = state
        moves[actor] = state?.move
        tracked[actor] = state == nil ? nil : tracked[actor] ?? false
        hooks?.setFailures(actor, state, cell)
    }

    /// The zone goes into one request only.
    func takeZone(of actor: ReferenceKey) -> NavigationAvoidZone? {
        zones.removeValue(forKey: actor)
    }

    /// After a load only the states of the save count.
    func adoptLoaded() {
        guard let loaded = hooks?.takeLoaded() else { return }
        zones = [:]
        moves = loaded.compactMapValues(\.move)
        tracked = loaded.mapValues { _ in false }
    }

    func noteLoaded(_ actor: ReferenceKey) {
        tracked[actor] = true
    }

    func wait(_ actor: ReferenceKey, seconds: Float) {
        moves[actor]?.seconds += max(seconds, 0)
    }
}

extension CellNPCMovers {
    private var ledger: NPCPathFailureLedger {
        streamer.npcMovementState.pathFailures
    }

    /// Counts a failed path, or clears the count after a completed one.
    func notePathOutcome(of actor: ReferenceKey, _ outcome: NPCPathOutcome) {
        streamer.npcMovementState.pathFailures.adoptLoaded()
        guard case let .failed(failure) = outcome else {
            clearFailures(of: actor)
            return
        }
        streamer.npcMovementState.pathFailures.zones[actor] = failure.zone
        if failure.cause == .stuck {
            streamer.navigationState.graph.addStuckSpot(at: failure.feet)
        }
        guard !failure.isCombat, ledger.talker != actor else {
            clearFailures(of: actor)
            return
        }
        var state = NPCPathFallbackRule.counting(
            ledger.failures(of: actor), at: failure.feet,
            in: SceneSpace(
                location: streamer.navigationState.graph.homeCell(of: failure.feet),
                worldspace: streamer.worldspaceEditorID
            )
        )
        state.move = ledger.moves[actor]
        if
            state.count >= NPCPathFallbackRule.failureLimit, state.move == nil,
            let goal = fallbackGoal(of: failure)
        {
            // Both searches start the count again, whatever they find.
            state.count = 0
            if !thinPathWorks(for: actor, after: failure) {
                state.move = fallbackMove(of: actor, from: goal, to: failure.feet)
            }
        }
        // An empty state is the same as none.
        streamer.npcMovementState.pathFailures.set(
            state.count < 1 && state.move == nil ? nil : state, of: actor, in: failure.cell
        )
    }

    /// Drops the count and the waiting move.
    private func clearFailures(of actor: ReferenceKey) {
        guard ledger.failures(of: actor) != nil else { return }
        streamer.npcMovementState.pathFailures.set(
            nil, of: actor, in: streamer.residents.cellLocation(of: actor)
        )
    }

    /// The point the path back starts at: the load door ahead, else the goal. Nil when it is
    /// on no loaded triangle, such as a goal in another cell: then no search runs.
    private func fallbackGoal(of failure: NPCPathFailure) -> SIMD3<Float>? {
        let graph = streamer.navigationState.graph
        if let door = failure.door {
            return graph.triangle(holding: door) == nil ? nil : door
        }
        guard
            let triangle = graph.triangle(holding: failure.goal),
            failure.targetSpace?.holds(graph.routes?.nodes[triangle.navmesh]?.location) ?? true
        else { return nil }
        return failure.goal
    }

    /// A whole path for a very thin actor shows that no move is needed.
    private func thinPathWorks(for actor: ReferenceKey, after failure: NPCPathFailure) -> Bool {
        var thin = pathQuery(for: actor, from: failure.start, to: failure.goal)
        thin.targetSpace = failure.targetSpace
        thin.capsuleRadius = NPCPathFallbackRule.thinRadius
        thin.goalRadius = NavigationPathQuery.actorGoalRadius
        guard
            streamer.navigationState.graph.triangle(holding: failure.feet) != nil,
            case let .path(path) = streamer.navigation.findPath(thin)
        else { return false }
        return !path.isIncomplete
    }

    /// The move to a point on the path from `goal` back to the actor.
    private func fallbackMove(
        of actor: ReferenceKey, from goal: SIMD3<Float>, to feet: SIMD3<Float>
    ) -> PathFallbackMove? {
        guard let entry = streamer.residents.referenceEntry(key: actor) else { return nil }
        let scale = NPCStandingTransform(movement: streamer.actors.npcMovement)
            .standingTransform(of: entry, in: streamer.stateSource()).scale
        let radius = moverBody(actor, scale: scale).capsule.radius
        let others = streamer.actors.npcMovement
            .crowd(standing: streamer.actors.npcStandingActors?() ?? [])
            .filter { $0.key != actor }
        var back = pathQuery(for: actor, from: goal, to: feet)
        back.capsuleRadius = radius
        back.goalRadius = NavigationPathQuery.actorGoalRadius
        back.avoidZones = NPCPathFallbackRule.zones(round: others, near: feet)
        guard
            case let .path(path) = streamer.navigation.findPath(back),
            let point = NPCPathFallbackRule.point(along: path.waypoints)
        else { return nil }
        let ground = streamer.navigationState.graph.ground(under: point)
        return PathFallbackMove(point: ground ?? point, radius: radius)
    }

    /// Clears the state of an actor that talks with the player or has unloaded, and moves each
    /// actor whose fallback point is due.
    func advancePathFallbacks(frameTime: Float) {
        streamer.npcMovementState.pathFailures.adoptLoaded()
        // A load clears the cells of the old session, which is no unload in the new one.
        guard ledger.hooks?.isLoading() != true else { return }
        if let talker = ledger.talker {
            clearFailures(of: talker)
        }
        for (actor, wasLoaded) in ledger.tracked.sorted(by: { $0.key < $1.key }) {
            guard let entry = streamer.residents.referenceEntry(key: actor) else {
                // The actor of a loaded save waits here until its cell is loaded.
                if wasLoaded {
                    clearFailures(of: actor)
                }
                continue
            }
            streamer.npcMovementState.pathFailures.noteLoaded(actor)
            if ledger.moves[actor] != nil {
                advanceMove(of: entry, frameTime: frameTime)
            }
        }
    }

    private func advanceMove(of entry: RuntimeReferenceEntry, frameTime: Float) {
        let actor = entry.key
        guard
            streamer.npcMovementState.carried[actor] == nil,
            ledger.hooks?.holdsStill(actor) != true
        else { return }
        streamer.npcMovementState.pathFailures.wait(actor, seconds: frameTime)
        let movement = streamer.actors.npcMovement
        guard
            let move = ledger.moves[actor],
            !movement.isWalking(actor), !movement.isSliding(actor),
            move.isDue(isSeen: isSeen(actor, or: move))
        else { return }
        clearFailures(of: actor)
        ledger.hooks?.leaveSeat(actor)
        jump(entry, to: move.point)
    }

    /// Writes the clocks of the waiting moves for a save.
    func persistPathFallbacks() {
        for (actor, move) in ledger.moves.sorted(by: { $0.key < $1.key }) {
            guard var state = ledger.failures(of: actor), state.move != move else { continue }
            state.move = move
            streamer.npcMovementState.pathFailures.set(
                state, of: actor, in: streamer.residents.cellLocation(of: actor)
            )
        }
    }

    /// Without a camera the actor counts as seen, so the move waits its full time.
    private func isSeen(_ actor: ReferenceKey, or move: PathFallbackMove) -> Bool {
        guard let hooks = ledger.hooks, !hooks.isDrawn(actor), let camera = hooks.camera()
        else { return true }
        return !camera.misses(standingOn: move.point, radius: move.radius)
    }

    private func jump(_ entry: RuntimeReferenceEntry, to point: SIMD3<Float>) {
        let old = NPCStandingTransform(movement: streamer.actors.npcMovement)
            .standingTransform(of: entry, in: streamer.stateSource())
        let transform = ReferenceTransformOverride(
            position: point, rotation: old.rotation, scale: old.scale, tilt: old.tilt
        )
        streamer.actors.placeStandingActor(entry.key, at: transform)
        let cell = navigationCell(at: point)
        let isHandoff = cell != nil && cell != streamer.residents.cellLocation(of: entry.key)
        deliverRest(NPCMovementPersistence(
            actor: entry.key, transform: transform, cell: cell,
            reason: isHandoff ? .cellHandoff : .halt
        ))
    }
}

extension CellStreamer.ActorSteps {
    /// What the session answers about failed paths, and where it keeps their count.
    public var npcPathFallback: NPCPathFallbackHooks? {
        get { streamer.npcMovementState.pathFailures.hooks }
        nonmutating set { streamer.npcMovementState.pathFailures.hooks = newValue }
    }
}
