// Where a dropped item goes, read from the camera, the collision, and the holder's place.
// See docs/opensky/items/dropped-items.md.

import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventory
public import OpenSkyInventoryInterface
import OpenSkyRenderCore
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension InventoryReadoutsAdapter {
    /// The sphere of the free-space test is this much smaller than the item, so that an item
    /// which stops against a wall does not count as inside it.
    static let touchMargin: Float = 0.1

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
        DropSpace(
            hit: { direction, reach in hit(from: drop.eye, along: direction, within: reach) },
            isClear: { middle in
                game.streamer.collision.isClear(
                    middle, radius: drop.radius - Self.touchMargin
                )
            }
        )
    }

    /// The nearer of the placed collision and the land.
    private func hit(
        from eye: SIMD3<Float>, along direction: SIMD3<Float>, within reach: Float
    ) -> Float? {
        let collision = game.streamer.collision
        let wall = InteractionRay(origin: eye, direction: direction, maximumDistance: reach)
            .flatMap { collision.nearestCollisionHit(ray: $0)?.distance }
        let land = TerrainRayMarch.firstHit(from: eye, along: direction, within: reach) {
            collision.sampleTerrain(at: $0)
        }?.distance
        return [wall, land].compactMap(\.self).min()
    }
}
