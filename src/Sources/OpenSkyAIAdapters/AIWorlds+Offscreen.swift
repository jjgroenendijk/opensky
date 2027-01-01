// The off-screen schedule's world, forwarded to its adapter.

public import OpenSkyAIPackages
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkySessionInterface
public import OpenSkyWorldInterface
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

    public func packageActorAwaitsRebuild(_ actor: ReferenceKey) -> Bool {
        offscreen.awaitsRebuild(actor)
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

    public func offscreenPathConnects(
        _ points: [OffscreenPathPoint], of actor: OffscreenActor
    ) -> Bool {
        offscreenPaths.connects(points, of: actor)
    }

    public func hasOffscreenNavmesh(at place: OffscreenPlace) -> Bool {
        offscreenPaths.navmesh(at: place) != nil
    }

    public func offscreenSpeed(of actor: OffscreenActor, runs: Bool) -> Float {
        offscreenPaths.speed(of: actor, runs: runs)
    }

    public func offscreenFlightSpeed(of actor: OffscreenActor, runs: Bool) -> Float? {
        offscreenPaths.flightSpeed(of: actor, runs: runs)
    }

    public func sayOffscreen(_ topic: FormID, speaker: ReferenceKey) {
        packageActs.speech.respondSilently(to: topic, speaker: speaker)
    }

    public func placeOffscreenActor(_ actor: ReferenceKey, at place: OffscreenPlace) {
        offscreen.placeOffscreenActor(actor, at: place)
    }

    public func haltDeparted(_ actor: ReferenceKey) -> SIMD3<Float>? {
        packageState.game.streamer.actors.haltDepartedActor(actor)
    }

    /// A seat holds its actor at a place that is in no cell build.
    public func standArrived(_ actor: ReferenceKey) {
        guard packageActorSeat(actor) == nil else { return }
        packageState.game.streamer.actors.standArrivedActor(actor)
    }

    public func respawnOffscreenActors(gameSeconds: Double) {
        AITimedRespawnAdapter(game: packageState.game, schedule: offscreen)
            .respawn(hour: gameSeconds / GameClock.secondsPerHour)
    }

    public func isDueToRespawn(_ actor: ReferenceKey, asListEntry: Bool) -> Bool {
        AITimedRespawnAdapter(game: packageState.game, schedule: offscreen)
            .isDue(actor, asListEntry: asListEntry)
    }

    public func skipLoadedWalks(seconds: Float) {
        packageState.game.streamer.actors.skipNPCWalks(seconds: seconds)
    }

    public func placeOnNavmesh(
        _ actor: ReferenceKey, spread: NavigationSpread?, heading: Float?
    ) -> Bool {
        AIOffscreenReads(owner: self).placeOnNavmesh(actor, spread: spread, heading: heading)
    }

    public func stopPlayerRest() {
        packageState.game.menuScreens.sleepWait.stopRest()
    }

    public var isWorldCovered: Bool {
        packageState.game.loadingScreens.isCovering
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

    /// How near another actor stands, its radius aside, that keeps an arriving one clear.
    private static let blockerReach: Float = 256

    /// The player and each other loaded actor nearby keep the arriving actor clear of them.
    func placeOnNavmesh(
        _ actor: ReferenceKey, spread: NavigationSpread?, heading: Float?
    ) -> Bool {
        let game = owner.packageState.game
        guard let feet = owner.packageActorPosition(actor) else { return false }
        var query = NavigationArrivalQuery(point: feet, radius: owner.packageActorRadius(actor))
        query.spread = spread
        let others = game.streamer.residentActorEntries().map(\.key).filter {
            $0 != actor && $0 != .player && !owner.packageActorIsDown($0)
        }
        query.blockers = (others + [.player]).compactMap { other in
            owner.packageActorPosition(other).map { point in
                let radius = owner.packageActorRadius(other)
                return NavigationBlocker(
                    point: point, radius: radius,
                    reach: other == .player ? .infinity : Self.blockerReach + radius
                )
            }
        }
        let clock = game.gameSession?.gameClock.totalGameSeconds ?? 0
        let formID = game.streamer.referenceEntry(key: actor)?.formID.rawValue ?? 0
        query.seed = clock.bitPattern &+ UInt64(formID)
        return game.streamer.actors.placeArrivingActor(actor, query, heading: heading)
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
