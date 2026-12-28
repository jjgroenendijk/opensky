// The paths of fighters: which ones fail, where one ends, and the point a walk heads for.
// See docs/skyrim/ai/navigation-off-mesh.md#combat-paths.

import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyNavigation
import OpenSkyWorldInterface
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

    /// Whether a triangle holds the actor's place, and nobody got stuck there.
    func standsOnNavmesh(_ actor: ReferenceKey) -> Bool {
        streamer.navigation.reconcileNavigation()
        let graph = streamer.navigationState.graph
        guard let place = standingPlace(of: actor) else { return false }
        return graph.triangle(holding: place) != nil && !graph.isInStuckSpot(place)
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

    public func npcStandsOnNavmesh(_ actor: ReferenceKey) -> Bool {
        movers.standsOnNavmesh(actor)
    }
}
