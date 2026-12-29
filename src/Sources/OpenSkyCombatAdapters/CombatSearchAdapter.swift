// The ground, the doors, and the fade of a combat search
// (docs/skyrim/combat/search.md).

public import OpenSkyCombat
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyNavigation
public import OpenSkySessionInterface
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `CombatSearchAdapter` reads from the session.
@MainActor
public protocol CombatSearchHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `CombatWorldAdapter`, over its own narrow host.
public struct CombatSearchAdapter: CombatSearchWorld {
    let game: any CombatSearchHost

    private static let fadeSeconds: Float = 0.5

    public var isIndoors: Bool {
        game.streamer.isInterior
    }

    public func tiles(in area: NavigationSearchArea) -> [NavigationSearchTile] {
        game.streamer.actors.npcSearchTiles(in: area)
    }

    public func seenTiles(
        of tiles: [NavigationSearchTile], by eye: NavigationSearchEye
    ) -> Set<NavigationTriangleID> {
        game.streamer.actors.npcSeenTiles(of: tiles, by: eye, within: NavigationSearchEye.reach)
    }

    public func ground(under point: SIMD3<Float>) -> SIMD3<Float>? {
        game.streamer.actors.npcGround(under: point)
    }

    public func hasClearWalk(from start: SIMD3<Float>, to end: SIMD3<Float>) -> Bool {
        game.streamer.actors.npcHasClearWalk(from: start, to: end)
    }

    public func spot(
        for key: ReferenceKey, _ hunt: CombatSearchHunt, where accepts: (SIMD3<Float>) -> Bool
    ) -> SIMD3<Float>? {
        var walk = CombatWalk(to: .zero)
        walk.area = hunt.area
        var search = NavigationSpotSearch(
            zones: hunt.avoids.map(\.avoided), rules: walk.limits.combat
        )
        search.estimate = hunt.estimate
        search.takesNearest = hunt.takesNearest
        return game.streamer.actors.npcFirstSpot(for: key, search: search, where: accepts)
    }

    public func doors(for key: ReferenceKey) -> [CombatSearchDoor] {
        let streamer = game.streamer
        guard game.effectsWorld.race(of: key)?.flags.contains(.neverOpensDoors) != true else {
            return []
        }
        let scenes = streamer.interiorScene.map { [$0] } ?? Array(streamer.composition.cells.values)
        return scenes.flatMap(\.doors).sorted { $0.reference.rawValue < $1.reference.rawValue }
            .compactMap { door in
                guard let entry = streamer.referenceEntry(formID: door.reference)
                else { return nil }
                return CombatSearchDoor(
                    key: entry.key, place: door.position,
                    standing: streamer.navmeshRoutes?.nearPoint(of: door.reference)
                        ?? door.position
                )
            }
    }

    /// The body stays gone until it comes back.
    public func fadeOut(_ key: ReferenceKey) {
        guard let bridge = game.scripts.bridge else { return }
        _ = bridge.fadeBodyOut(key, seconds: Self.fadeSeconds) { [weak game] in
            game.map { Self(game: $0).fadeOut(key) }
        }
    }

    public func comeBack(_ key: ReferenceKey) {
        game.scripts.bridge?.fadeBodyBackIn(key)
        guard let actor = game.actorWorld.combatActor(key: key) else { return }
        game.streamer.restActor(key, at: ReferenceTransformOverride(
            position: actor.feet, rotation: SIMD3(0, 0, actor.heading + .pi)
        ))
    }
}
