// Where a dropped item goes, read from the camera, the collision, and the holder's place.
// See docs/opensky/items/dropped-items.md.

import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventory
public import OpenSkyInventoryInterface
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `InventoryDropsAdapter` reads from the session.
@MainActor
public protocol InventoryDropsHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var inventory: any InventoryPort { get }
    var ragdollWorld: any RagdollWorldPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `InventoryWorldAdapter`, over its own narrow host.
public struct InventoryDropsAdapter {
    let game: any InventoryDropsHost
}

extension InventoryDropsAdapter {
    /// The player's next place on the drop fan, or nil without a session or a resident cell.
    public func dropPlacement(of item: FormID?) -> DropPlacement? {
        guard let gameSession = game.gameSession, let location = game.streamer.currentCellLocation
        else { return nil }
        let runtime = game.inventory.runtime
        let bounds = item.flatMap { runtime?.inventory.baselines.items.definition($0)?.bounds }
        let eye = gameSession.playerEyePosition
        let walker = gameSession.walkController
        let scale = game.actorWorld.combatActor(key: .player)?.scale ?? 1
        var drop = PlayerDrop(
            eye: eye, direction: gameSession.freeFlyCamera.forward,
            feet: eye - SIMD3(0, 0, walker.eyeHeight)
        )
        drop.bodyRadius = walker.bodyRadius
        drop.distance = (runtime?.dropDistance ?? 100) * scale
        drop.radius = bounds?.radius3D ?? 0
        drop.centre = bounds?.centre ?? .zero
        let halfWidth = DropFan.halfWidth(radius: drop.radius, distance: drop.distance)
        let turn = DropFan.turn(after: runtime?.keptDropTurn, halfWidth: halfWidth)
        drop.direction = DropFan.turned(drop.direction, by: turn)
        var placement = DropPlacement(
            location: location, worldspace: game.streamer.residentWorldspace,
            position: PlayerDropRule.position(of: drop, in: space(for: drop))
        )
        placement.keptTurn = DropFan.kept(turn: turn, halfWidth: halfWidth)
        return placement
    }

    /// A live actor drops from where it stands; anything else from its loaded or stored place.
    public func holderDropPlacement(of holder: ReferenceKey) -> DropPlacement? {
        guard
            let place = game.scripts.bridge?.placement(of: holder), let location = place.location
        else { return nil }
        var origin = place.state.transform.placement
        if let actor = game.actorWorld.combatActor(key: holder) {
            origin = PlacedReference.Placement(
                position: actor.feet, rotation: SIMD3(0, 0, actor.heading)
            )
        }
        return HolderDropRule.placement(from: origin, in: location, worldspace: place.worldspace)
    }

    private func space(for drop: PlayerDrop) -> DropSpace {
        let obstacles = DropObstacles(
            collision: game.streamer.collision, actors: game.actorWorld.combatActors(),
            hitBodies: game.ragdollWorld.hitBodies
        )
        return DropSpace(
            hit: { direction, reach in
                hit(from: drop.eye, along: direction, within: reach, in: obstacles)
            },
            isClear: { obstacles.isClear($0, radius: drop.radius) }
        )
    }

    /// The nearer of the obstacles and the land.
    private func hit(
        from eye: SIMD3<Float>, along direction: SIMD3<Float>, within reach: Float,
        in obstacles: DropObstacles
    ) -> Float? {
        let wall = InteractionRay(origin: eye, direction: direction, maximumDistance: reach)
            .flatMap { ray in
                InteractionRaycaster.nearestHit(
                    ray: ray, shapes: obstacles.shapes(overlapping: ray.bounds)
                )?.distance
            }
        let land = TerrainRayMarch.firstHit(from: eye, along: direction, within: reach) {
            game.streamer.collision.sampleTerrain(at: $0)
        }?.distance
        return [wall, land].compactMap(\.self).min()
    }
}
