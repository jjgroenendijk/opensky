// The loaded actors after time passed at once, and where one stands that comes into the
// loaded area (docs/skyrim/actors/unloaded-actors.md).

import OpenSkyAIPackages
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyNavigation
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension CellStreamer.ActorSteps {
    /// Walks each loaded actor on along its path for `seconds`, with no collision.
    public func skipNPCWalks(seconds: Float) {
        bindNPCMovementCallbacks()
        let skipped = npcMovement.skipWalks(seconds: seconds) { [movers] point in
            movers.navigationCell(at: point)
        }
        for walk in skipped {
            for door in walk.doors {
                onNPCDoorCrossing?(walk.actor, door)
            }
            if let handoff = walk.handoff {
                movers.deliverRest(handoff)
            }
        }
        onNPCPosesChanged?(npcMovement.instanceDeltas())
    }

    /// Ends the actor's walk and stands it on the navmesh point of `query`. False when the
    /// query finds no point.
    @discardableResult
    public func placeArrivingActor(
        _ actor: ReferenceKey, _ query: NavigationArrivalQuery, heading: Float?
    ) -> Bool {
        streamer.navigation.reconcileNavigation()
        guard
            let point = arrivalPoint(query),
            let entry = streamer.residents.referenceEntry(key: actor)
        else { return false }
        stopActor(actor)
        let standing = NPCStandingTransform(movement: npcMovement)
            .standingTransform(of: entry, in: streamer.stateSource())
        var rotation = standing.rotation
        rotation.z = heading ?? rotation.z
        let transform = ReferenceTransformOverride(
            position: point, rotation: rotation, scale: standing.scale, tilt: standing.tilt
        )
        placeStandingActor(actor, at: transform)
        let cell = movers.navigationCell(at: point)
        movers.deliverRest(NPCMovementPersistence(
            actor: actor, transform: transform, cell: cell,
            reason: cell == streamer.residents.cellLocation(of: actor) ? .halt : .cellHandoff
        ))
        return true
    }

    /// Without a triangle far enough away, a new game takes any direction and the height of
    /// the land.
    private func arrivalPoint(_ query: NavigationArrivalQuery) -> SIMD3<Float>? {
        let graph = streamer.navigationState.graph
        if let point = graph.arrivalPoint(query) {
            return point
        }
        guard let spread = query.spread, spread.startsGame else { return nil }
        let flat = spread.startPoint(seed: query.seed)
        return streamer.collision.landHeight(at: flat).map { SIMD3(flat.x, flat.y, $0) }
    }
}
