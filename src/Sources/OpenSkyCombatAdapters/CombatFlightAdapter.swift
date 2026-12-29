// The doors, the paths, and the voice of an actor that flees in a fight
// (docs/skyrim/combat/fleeing.md#the-door).

public import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import simd

/// What `CombatFlightAdapter` reads from the session.
@MainActor
public protocol CombatFlightHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var storyWorld: any StoryWorldPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `CombatWorldAdapter`, over its own narrow host.
public struct CombatFlightAdapter: CombatFlightWorld {
    private static let fleeSubtype = "FLEE"

    let game: any CombatFlightHost
    let search: CombatSearchAdapter

    public func doors(for key: ReferenceKey) -> [CombatSearchDoor] {
        guard
            let lookup = game.streamer.placedRecords,
            let feet = game.actorWorld.combatActor(key: key)?.feet
        else { return [] }
        return search.doors(for: key).filter { door in
            lookup.teleportDoor(door.key).map {
                lookup.keepsEncounterZone(through: $0, from: feet)
            } ?? false
        }
    }

    /// No path of a fighter crosses a load door, so the last steps are a plain walk.
    public func leave(_ key: ReferenceKey, by door: CombatSearchDoor) -> Bool {
        guard
            let lookup = game.streamer.placedRecords,
            let destination = lookup.teleportDoor(door.key)?.reference.teleportDestination
        else { return false }
        var request = ActorMoveRequest(key, to: destination.placement.position)
        request.gait = .run
        request.targetSpace = lookup.interiorCell(holding: destination.door).map { .interior($0) }
            ?? lookup.worldFormID(holding: destination.door).map { .world($0) }
        return game.streamer.actors.moveActor(request) == .started
    }

    public func firstReached(
        of key: ReferenceKey, among goals: [SIMD3<Float>], avoiding zones: [CombatWalk.Zone]
    ) -> Int? {
        game.streamer.actors.npcFirstReached(
            of: key, among: goals, avoiding: zones.map(\.avoided)
        )
    }

    public func sayFleeLine(_ key: ReferenceKey, to target: ReferenceKey) {
        game.storyWorld.sayTopic(FourCC(code: Self.fleeSubtype), speaker: key, lookAt: target)
    }
}
