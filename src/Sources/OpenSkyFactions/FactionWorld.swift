// The world side of the faction domain: what `FactionCoordinator` reads from
// the running session. The app answers it; a test passes a fake.
// See docs/opensky/core/coordinators.md.

public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldState

/// What `FactionCoordinator` reads from the running world.
@MainActor
public protocol FactionWorld: AnyObject {
    /// Nil when `key` is not the player and not a resident actor.
    func actorValueHolder(for key: ReferenceKey) -> ActorValueHolder?
    /// Every resident actor other than the player.
    func residentActorKeys() -> [ReferenceKey]
    /// The `NPC_` record an actor was placed from, loaded or not.
    func placedActorBase(of key: ReferenceKey) -> FormID?
    func cellLocation(of key: ReferenceKey) -> CellSceneLocation?
    /// The actor whose spell commands `key`, or nil when nobody does.
    func commander(of key: ReferenceKey) -> ReferenceKey?
    /// The target list of `key`. Empty when it is not in combat.
    func combatTargets(of key: ReferenceKey) -> Set<ReferenceKey>
    func isChild(_ key: ReferenceKey) -> Bool
    /// Whether the package `key` runs switches its aggro radius off.
    func packageStopsWarnings(of key: ReferenceKey) -> Bool
    var gameClock: GameClock? { get }
    /// Makes `observer` detect again at its next detection update.
    func detectAgain(_ observer: ReferenceKey)
}
