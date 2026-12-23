// The off-screen schedule's world, forwarded to its adapter.

public import OpenSkyAIPackages
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension AIWorlds {
    var offscreen: AIOffscreenScheduleAdapter {
        AIOffscreenScheduleAdapter(
            game: packageState.game, cache: offscreenHomes, packageMoves: packageMoves
        )
    }

    private var offscreenPaths: AIOffscreenPathAdapter {
        AIOffscreenPathAdapter(game: packageState.game, schedule: offscreen)
    }

    public func offscreenActors() -> [OffscreenActor] {
        offscreen.offscreenActors()
    }

    public func offscreenArrival(_ actor: ReferenceKey) -> OffscreenActor? {
        offscreen.offscreenArrival(actor)
    }

    public func offscreenPlace(
        of location: Package.Location, actor: OffscreenActor
    ) -> OffscreenPlace? {
        offscreen.offscreenPlace(of: location, actor: actor)
    }

    public func isLoaded(_ place: OffscreenPlace) -> Bool {
        offscreen.isLoaded(place)
    }

    public func offscreenTarget(_ reference: ReferenceKey) -> OffscreenTarget? {
        offscreenPaths.target(reference)
    }

    public func offscreenPatrol(
        from start: Package.Target, actor: OffscreenActor
    ) -> [OffscreenPatrolStop] {
        offscreenPaths.patrol(from: start, actor: actor)
    }

    public func offscreenPath(
        of actor: OffscreenActor, to goal: OffscreenPlace
    ) -> [OffscreenPathPoint]? {
        offscreenPaths.path(of: actor, to: goal)
    }

    public func hasOffscreenNavmesh(at place: OffscreenPlace) -> Bool {
        offscreenPaths.navmesh(at: place) != nil
    }

    public func offscreenSpeed(of actor: OffscreenActor, runs: Bool) -> Float {
        offscreenPaths.speed(of: actor, runs: runs)
    }

    public func sayOffscreen(_ topic: FormID, speaker: ReferenceKey) {
        _ = packageActs.speech.respond(to: topic, speaker: speaker)
    }

    public func placeOffscreenActor(_ actor: ReferenceKey, at place: OffscreenPlace) {
        offscreen.placeOffscreenActor(actor, at: place)
    }

    public func respawnOffscreenActors(gameSeconds: Double) {
        AITimedRespawnAdapter(game: packageState.game, schedule: offscreen)
            .respawn(hour: gameSeconds / GameClock.secondsPerHour)
    }

    public var offscreenTimescale: Float {
        AIOffscreenReads(owner: self).offscreenTimescale
    }

    public func offscreenLevel(of actor: OffscreenActor) -> AIProcessLevel {
        AIOffscreenReads(owner: self).offscreenLevel(of: actor)
    }

    public func offscreenStopwatch() -> () -> Double {
        AIOffscreenReads(owner: self).offscreenStopwatch()
    }
}

/// Reads the offscreen timescale and an actor's process level.
struct AIOffscreenReads {
    let owner: AIWorlds

    func offscreenStopwatch() -> () -> Double {
        let watch = Stopwatch()
        return { watch.milliseconds }
    }

    var offscreenTimescale: Float {
        let packageState = owner.packageState
        return packageState.game.gameSession?.currentTimescale ?? GameClock.defaultTimescale
    }

    func offscreenLevel(of actor: OffscreenActor) -> AIProcessLevel {
        let packageState = owner.packageState
        return OffscreenScheduleCore.level(
            of: actor.place, residentWorldspace: packageState.game.streamer.residentWorldspace
        )
    }
}
