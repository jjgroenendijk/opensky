// The weather state the world map saves before it forces its own weather, and puts back
// when the map camera ends (docs/skyrim/ui/world-map.md#world-map), and the weather of a
// saved game (docs/skyrim/formats/ess.md#weather-table).

public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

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

/// The region that picked the weather of a loaded save.
nonisolated struct LoadedRegion {
    let region: FormID?
}

nonisolated extension WeatherSystem {
    /// The weather for a saved game; nil when there is none.
    public func savedWeather() -> SavedWeather<FormID>? {
        guard let toWeather else { return nil }
        var saved = SavedWeather(
            weather: toWeather, age: gameHoursSinceTransitionStart, progress: transitionProgress,
            isAccelerated: transitionSpeed > 1
        )
        saved.previous = outgoingWeatherID
        saved.chosen = pendingBaseWeather ?? (forced == nil ? toWeather : nil)
        saved.override = forced
        saved.region = weatherRegion
        saved.worldspace = worldspaceFormID.map { FormID($0) }
        return saved
    }

    /// Puts in the weather of a loaded game. A form that is no weather here counts as empty;
    /// without a weather, the place picks one.
    public func loadWeather(_ saved: SavedWeather<FormID>) {
        if
            let world = saved.worldspace?.rawValue,
            store.worldspaceByEditorID.values.contains(world),
            world != worldspaceFormID
        {
            worldspaceFormID = world
            currentRegions = []
        }
        pendingBaseWeather = nil
        choosesAfterRelease = false
        forced = known(saved.override)
        overrideExpires = forced != nil
        guard let weather = known(saved.weather) else {
            loadedRegion = nil
            gameHoursSinceRoll = 0
            if let pick = forced ?? pickAutomatic() {
                beginTransition(to: pick, transition: .instant)
            }
            return
        }
        beginTransition(to: weather, transition: .instant)
        if let previous = known(saved.previous), previous != weather {
            fromWeather = previous
            transitionProgress = simd_clamp(saved.progress, 0, 1)
            transitionGameHours = Self.transitionHours(
                delta: store.weather(weather)?.data?.transDelta ?? 0
            )
            transitionSpeed = saved.isAccelerated ? max(transitionAcceleration, 0) + 1 : 1
        }
        gameHoursSinceTransitionStart = max(saved.age, 0)
        gameHoursSinceRoll = gameHoursSinceTransitionStart
        if forced == nil, let chosen = known(saved.chosen), chosen != weather {
            pendingBaseWeather = chosen
        }
        loadedRegion = LoadedRegion(region: saved.region)
    }

    /// Whether the new regions keep the weather of a loaded game: they do until a region
    /// other than the saved one picks the weather.
    func keepsLoadedWeather() -> Bool {
        guard let loadedRegion else { return false }
        guard let weatherRegion else { return true }
        self.loadedRegion = nil
        return weatherRegion == loadedRegion.region
    }

    /// The current region that picks the weather.
    private var weatherRegion: FormID? {
        WeatherSelection.region(
            worldspace: worldspaceFormID, regionIDs: currentRegions, store: store
        )?.formID
    }

    private func known(_ weather: FormID?) -> FormID? {
        weather.flatMap { store.weather($0) == nil ? nil : $0 }
    }
}
