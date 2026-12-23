// The weather state the world map saves before it forces its own weather, and puts back
// when the map camera ends (docs/skyrim/ui/world-map.md#world-map).

public import OpenSkyFormatsESM

nonisolated extension WeatherSystem {
    /// Every value that picks the weather and moves its transition on.
    public struct SavedState: Equatable, Sendable {
        let forced: FormID?
        let epoch: UInt64
        let fromWeather: FormID?
        let toWeather: FormID?
        let transitionProgress: Float
        let transitionGameHours: Float
        let gameHoursSinceRoll: Float
        let gameHoursSinceTransitionStart: Float
        let heldGameHours: Float
        let overrideExpires: Bool
        let pendingBaseWeather: FormID?
        let choosesAfterRelease: Bool
        let transitionSpeed: Float
    }

    public func savedState() -> SavedState {
        SavedState(
            forced: forced, epoch: epoch, fromWeather: fromWeather, toWeather: toWeather,
            transitionProgress: transitionProgress, transitionGameHours: transitionGameHours,
            gameHoursSinceRoll: gameHoursSinceRoll,
            gameHoursSinceTransitionStart: gameHoursSinceTransitionStart,
            heldGameHours: heldGameHours,
            overrideExpires: overrideExpires, pendingBaseWeather: pendingBaseWeather,
            choosesAfterRelease: choosesAfterRelease, transitionSpeed: transitionSpeed
        )
    }

    /// Puts `state` back; the next `update` resolves its blend.
    public func restore(_ state: SavedState) {
        forced = state.forced
        epoch = state.epoch
        fromWeather = state.fromWeather
        toWeather = state.toWeather
        transitionProgress = state.transitionProgress
        transitionGameHours = state.transitionGameHours
        gameHoursSinceRoll = state.gameHoursSinceRoll
        gameHoursSinceTransitionStart = state.gameHoursSinceTransitionStart
        heldGameHours = state.heldGameHours
        overrideExpires = state.overrideExpires
        pendingBaseWeather = state.pendingBaseWeather
        choosesAfterRelease = state.choosesAfterRelease
        transitionSpeed = state.transitionSpeed
    }
}
