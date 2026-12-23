// A rest and a fast travel pass time for the actors at once
// (docs/skyrim/actors/unloaded-actors.md#time-skips).

import OpenSkyFormatsCore
import OpenSkyGameData
import OpenSkyWorldState

extension PackageCoordinator {
    /// The Low actors update once for so many game seconds of a rest.
    static let lowRestSeconds: Double = 3600

    public func beginRest() {
        lowRestDue = 0
    }

    /// One step of a rest, after the clock moved. A loaded actor only walks on.
    public func passRestStep(gameSeconds: Double) {
        lowRestDue += gameSeconds
        pass(.rest(gameSeconds: gameSeconds, timescale: timescale), levels: [.middleLow])
        guard lowRestDue >= Self.lowRestSeconds else { return }
        lowRestDue -= Self.lowRestSeconds
        let hour = PackageTimeSkip.rest(
            gameSeconds: Self.lowRestSeconds, timescale: timescale
        )
        passOffscreen(hour, levels: [.low])
    }

    /// Every actor picks its package again at the next update, and each loaded one is placed
    /// as on an arrival.
    public func endRest() {
        restHasEnded = true
        stopStandingMeals()
        offscreen.endRest()
    }

    /// A fast travel, after the clock moved. `seconds` is its real time.
    public func passTravel(seconds: Float) {
        pass(.travel(seconds: seconds, timescale: timescale), levels: [.middleLow, .low])
    }

    private func pass(_ skip: PackageTimeSkip, levels: [AIProcessLevel]) {
        (world as? any OffscreenScheduleWorld)?.skipLoadedWalks(seconds: skip.walkSeconds)
        passOffscreen(skip, levels: levels)
    }

    private func passOffscreen(_ skip: PackageTimeSkip, levels: [AIProcessLevel]) {
        guard
            let offscreenWorld = world as? any OffscreenScheduleWorld,
            let clock = offscreenWorld.packageClock
        else { return }
        offscreen.aliasStacks = offscreenWorld.packageAliasStacks()
        let pass = OffscreenSkipPass(
            skip: skip, levels: levels, clock: clock, residents: Set(registeredActors.keys),
            context: offscreenWorld.packageConditionContext(clock: clock)
        )
        offscreen.run(pass, world: offscreenWorld)
    }

    private var timescale: Float {
        (world as? any OffscreenScheduleWorld)?.offscreenTimescale ?? GameClock.defaultTimescale
    }
}
