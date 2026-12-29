// The paths of fighters: which ones fail, where one ends, and the point a walk heads for.
// See docs/skyrim/ai/navigation-off-mesh.md#combat-paths.

import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyNavigation
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension CellNPCMovers {
    /// A path that stops short of its goal counts only when it ends further than this from
    /// its start, so the fighter gets nearer.
    static let leastPartialLength: Float = 64

    /// The path of a fighter. It fails at once when either end stands in a cell without
    /// navmesh data, or when the path ends further than `tolerance` from the goal.
    func combatPath(
        _ query: NavigationPathQuery, within tolerance: Float?
    ) -> NavigationPathResult {
        streamer.navigation.reconcileNavigation()
        guard hasNavmesh(at: query.start) else { return .miss(.startProjection) }
        guard hasNavmesh(at: query.target) else { return .miss(.targetProjection) }
        var query = query
        query.isCombat = true
        let result = plannedPath(query, staticVia: nil)
        guard case let .path(path) = result, let end = path.waypoints.last else { return result }
        let isUseful = Self.isUseful(
            end: end, from: query.start, to: query.target, tolerance: tolerance
        )
        return isUseful ? result : .miss(.disconnected)
    }

    static func isUseful(
        end: SIMD3<Float>, from start: SIMD3<Float>, to goal: SIMD3<Float>, tolerance: Float?
    ) -> Bool {
        let short = simd_distance(end, goal)
        if let tolerance, short > tolerance {
            return false
        }
        return short <= leastPartialLength || simd_distance(end, start) > leastPartialLength
    }

    func combatPathEnd(of actor: ReferenceKey, to point: SIMD3<Float>) -> SIMD3<Float>? {
        guard let place = standingPlace(of: actor) else { return nil }
        let query = pathQuery(for: actor, from: place, to: point, isCombat: true)
        guard case let .path(path) = combatPath(query, within: nil) else { return nil }
        return path.waypoints.last
    }

    func combatPathLength(
        of actor: ReferenceKey, to point: SIMD3<Float>, along limits: WalkLimits,
        within tolerance: Float
    ) -> Float? {
        guard let place = standingPlace(of: actor) else { return nil }
        var query = pathQuery(for: actor, from: place, to: point, isCombat: true)
        query.avoidZones = limits.zones.map { $0.fitted(to: query.capsuleRadius) }
        query.combat = limits.combat
        guard case let .path(path) = combatPath(query, within: tolerance) else { return nil }
        return zip([place] + path.waypoints, path.waypoints)
            .reduce(0) { $0 + simd_distance($1.0, $1.1) }
    }

    /// Whether a triangle holds the actor's place, and nobody got stuck there.
    func standsOnNavmesh(_ actor: ReferenceKey) -> Bool {
        streamer.navigation.reconcileNavigation()
        let graph = streamer.navigationState.graph
        guard let place = standingPlace(of: actor) else { return false }
        return graph.triangle(holding: place) != nil && !graph.isInStuckSpot(place)
    }

    func straightWay(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float
    ) -> NavigationStraightWay {
        streamer.navigation.reconcileNavigation()
        return streamer.navigationState.graph.straightWay(from: start, to: goal, radius: radius)
    }

    func firstReached(of actor: ReferenceKey, among goals: [SIMD3<Float>]) -> Int? {
        guard let query = searchQuery(for: actor) else { return nil }
        return streamer.navigationState.graph.firstReached(query, among: goals)
    }

    func firstSpot(
        for actor: ReferenceKey, search: NavigationSpotSearch,
        where accepts: (SIMD3<Float>) -> Bool
    ) -> SIMD3<Float>? {
        guard var query = searchQuery(for: actor) else { return nil }
        query.avoidZones = search.zones
        query.combat = search.rules
        return streamer.navigationState.graph.firstSpot(query, where: accepts)
    }

    /// The query of a search from where a fighter stands, which has no goal of its own.
    private func searchQuery(for actor: ReferenceKey) -> NavigationPathQuery? {
        streamer.navigation.reconcileNavigation()
        return standingPlace(of: actor).map {
            pathQuery(for: actor, from: $0, to: $0, isCombat: true)
        }
    }

    private func standingPlace(of actor: ReferenceKey) -> SIMD3<Float>? {
        guard
            let entry = streamer.residents.referenceEntry(key: actor), entry.placedActor != nil
        else { return nil }
        return NPCStandingTransform(movement: streamer.actors.npcMovement)
            .standingTransform(of: entry, in: streamer.stateSource()).position
    }

    private func hasNavmesh(at point: SIMD3<Float>) -> Bool {
        let cell = streamer.interiorScene?.location
            ?? .exterior(CellCoordinate(containing: point))
        return streamer.navigationState.graph.hasNavmesh(in: cell)
    }
}

extension CellStreamer.ActorSteps {
    public func npcPathPoint(of actor: ReferenceKey) -> SIMD3<Float>? {
        npcMovement.pathPoint(of: actor)
    }

    @discardableResult
    public func faceNPCWalk(of actor: ReferenceKey, on point: SIMD3<Float>?) -> Bool {
        npcMovement.faceWalk(of: actor, on: point)
    }

    public func npcCombatPathEnd(
        of actor: ReferenceKey, to point: SIMD3<Float>
    ) -> SIMD3<Float>? {
        movers.combatPathEnd(of: actor, to: point)
    }

    public func npcCombatPathLength(
        of actor: ReferenceKey, to point: SIMD3<Float>, along limits: WalkLimits,
        within tolerance: Float
    ) -> Float? {
        movers.combatPathLength(of: actor, to: point, along: limits, within: tolerance)
    }

    public func npcStraightWay(
        from start: SIMD3<Float>, to goal: SIMD3<Float>, radius: Float
    ) -> NavigationStraightWay {
        movers.straightWay(from: start, to: goal, radius: radius)
    }

    public func npcFirstReached(of actor: ReferenceKey, among goals: [SIMD3<Float>]) -> Int? {
        movers.firstReached(of: actor, among: goals)
    }

    public func npcFirstSpot(
        for actor: ReferenceKey, search: NavigationSpotSearch,
        where accepts: (SIMD3<Float>) -> Bool
    ) -> SIMD3<Float>? {
        movers.firstSpot(for: actor, search: search, where: accepts)
    }

    public func npcStandsOnNavmesh(_ actor: ReferenceKey) -> Bool {
        movers.standsOnNavmesh(actor)
    }
}
