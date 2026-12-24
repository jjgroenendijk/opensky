// Weather runtime: region and climate selection, timed transitions, and the time-of-day
// blend, giving a `ResolvedWeather` and `WindState` each frame. Owned by the main-thread
// draw loop. See docs/skyrim/sky/weather.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyRenderCore
import OpenSkyShaderTypes
public import OpenSkyWorldInterface
public import OpenSkyWorldState
import simd

nonisolated public final class WeatherSystem {
    public typealias Transition = WeatherTransition

    public let store: WeatherStore
    /// `fWeatherTransAccel`: an accelerated fade runs this plus 1 times faster.
    public var transitionAcceleration = SkySettings.vanilla.weatherTransAccel
    /// `fWeatherCloudSpeedMax`: scales every cloud layer's drift.
    public var cloudSpeedMax = SkySettings.vanilla.weatherCloudSpeedMax
    public internal(set) var worldspaceFormID: UInt32?

    // MARK: Tuning constants (documented in docs/skyrim/sky/weather.md)

    /// Reroll cadence in game hours at `baseVolatility`, and for a climate without `TNAM`.
    static let rerollGameHours: Float = 6
    /// The `SkyrimClimate` volatility, which keeps the six-hour cadence.
    static let baseVolatility: Float = 50
    /// `fWeatherTransMin` and `fWeatherTransMax`: the fade length in game hours.
    static let transitionMinHours: Float = 0.01
    static let transitionMaxHours: Float = 0.25

    // MARK: Selection + transition state

    /// XCLR regions of the current exterior cell; drives region selection.
    public internal(set) var currentRegions: [FormID] = []
    /// The region of a loaded save, until the player's place names its own.
    var loadedRegion: LoadedRegion?
    /// Forced weather override; nil = automatic selection.
    public internal(set) var forced: FormID?
    /// Reroll epoch — part of the deterministic pick seed.
    var epoch: UInt64 = 0
    /// Settled source weather of the active blend (== `toWeather` when idle).
    var fromWeather: FormID?
    /// Target weather the blend is moving toward.
    var toWeather: FormID?
    /// 0 -> fully `fromWeather`, 1 -> fully `toWeather`.
    var transitionProgress: Float = 1
    var transitionGameHours: Float = 0
    var gameHoursSinceRoll: Float = 0
    /// Game hours since the last transition started; a script override ends after the
    /// climate's hold time.
    var gameHoursSinceTransitionStart: Float = 0
    /// Game hours that passed with no sky since the running transition last moved.
    var heldGameHours: Float = 0
    /// A script override expires; one forced from the debug tools holds.
    var overrideExpires = false
    /// A non-override `SetActive` request, waiting for the running transition to end.
    public internal(set) var pendingBaseWeather: FormID?
    /// After a released or expired override, the next free update chooses again.
    var choosesAfterRelease = false
    /// How many times faster the running transition advances; 1 unless accelerated.
    var transitionSpeed: Float = 1
    /// Cached resolve at the last update — recomputed only on update().
    public private(set) var resolvedWeather: ResolvedWeather?
    /// Freezes only weather cross-fade progress. Time-of-day resolution and
    /// precipitation particle playback continue, enabling a stable mid-storm
    /// inspection frame in the main app.
    var transitionsPaused = false
    /// Current globals, for the CLMT WLST global on each weather chance. Nil keeps the
    /// authored chances. Replaced by `setGlobalResolution(_:)`.
    public private(set) var globalResolution: GlobalResolution?

    public init(store: WeatherStore, worldspaceFormID: UInt32?) {
        self.store = store
        self.worldspaceFormID = worldspaceFormID
        // Seed an initial automatic pick so the first frame already has weather.
        let initial = pickAutomatic()
        fromWeather = initial
        toWeather = initial
    }

    /// Convenience: resolve the store + worldspace from an ESM file by editor
    /// ID. Returns nil when the plugin carries no weather data at all.
    convenience init?(file: ESMFile, worldspaceEditorID: String) {
        self.init(loadOrder: LoadOrderPlugins(file: file), worldspaceEditorID: worldspaceEditorID)
    }

    public convenience init?(loadOrder: LoadOrderPlugins, worldspaceEditorID: String) {
        let store = WeatherStore(loadOrder: loadOrder)
        guard !store.weathers.isEmpty else { return nil }
        self.init(
            store: store,
            worldspaceFormID: store.worldspaceByEditorID[worldspaceEditorID]
        )
    }

    // MARK: Published outputs

    /// Current published wind (blended across a transition). Calm when no
    /// weather is active.
    public var currentWind: WindState {
        resolvedWeather?.wind ?? .calm
    }

    /// The speed of `currentWind`, 0 to 1.
    public var windSpeed: Float {
        currentWind.speed
    }

    /// FormID of the weather being transitioned toward, nil when inactive.
    public var currentWeatherID: FormID? {
        toWeather
    }

    /// The weather an unfinished blend moves away from; nil when settled.
    public var outgoingWeatherID: FormID? {
        guard transitionProgress < 1, fromWeather != toWeather else { return nil }
        return fromWeather
    }

    public var currentWeatherEditorID: String? {
        toWeather.flatMap { store.weather($0)?.editorID }
    }

    /// 0-1 progress of the active transition (1 when settled).
    public var transitionFraction: Float {
        transitionProgress
    }

    /// The weathers the current look blends, with the eased weights the sky uses.
    public var blendedWeathers: [(weather: FormID, weight: Float)] {
        guard let toWeather else { return [] }
        guard transitionProgress < 1, let fromWeather, fromWeather != toWeather else {
            return [(toWeather, 1)]
        }
        let time = transitionProgress * transitionProgress * (3 - 2 * transitionProgress)
        return [(fromWeather, 1 - time), (toWeather, time)]
    }

    /// The four time-of-day weights at `hour` under this worldspace's climate.
    public func timeOfDayWeights(hour: Float) -> TimeOfDayWeights {
        TimeOfDayWeights(hour: hour, timing: climateTiming())
    }

    // MARK: Inputs

    /// Feeds the current exterior cell's XCLR regions. A changed region set
    /// rerolls immediately (a new region may bring different weather), unless a
    /// weather is forced.
    public func setRegions(_ regions: [FormID]) {
        guard regions != currentRegions else { return }
        currentRegions = regions
        guard !keepsLoadedWeather(), forced == nil else { return }
        reroll(startTransition: true)
    }

    /// A new worldspace brings its own climate, so the weather snaps to a new pick
    /// unless one is forced.
    public func setWorldspace(editorID: String) {
        let formID = store.worldspaceByEditorID[editorID]
        guard formID != worldspaceFormID else { return }
        worldspaceFormID = formID
        currentRegions = []
        loadedRegion = nil
        guard forced == nil, let weather = pickAutomatic() else { return }
        gameHoursSinceRoll = 0
        beginTransition(to: weather, transition: .instant)
    }

    /// Adopts new global values and, unless a weather is forced, rerolls so the
    /// changed chances are visible immediately rather than at the next
    /// six-game-hour boundary. That is what makes a mutated weather-chance
    /// global observable in the running app.
    public func setGlobalResolution(
        _ resolution: GlobalResolution?,
        reroll shouldReroll: Bool = true
    ) {
        globalResolution = resolution
        guard shouldReroll, forced == nil else { return }
        gameHoursSinceRoll = 0
        reroll(startTransition: true)
    }

    /// Forces `weather` (nil resumes automatic selection). Instant snaps;
    /// timed cross-fades over the derived duration.
    public func forceWeather(_ weather: FormID?, transition: Transition) {
        forced = weather
        overrideExpires = false
        pendingBaseWeather = nil
        choosesAfterRelease = false
        guard let weather else {
            // Resume auto: keep showing the settled weather, let rerolls take
            // over from here.
            gameHoursSinceRoll = 0
            return
        }
        beginTransition(to: weather, transition: transition)
    }

    /// Drops a forced weather and snaps to a pick for the current place, as arriving in
    /// a worldspace does.
    public func resumeAutomatic() {
        forced = nil
        overrideExpires = false
        pendingBaseWeather = nil
        choosesAfterRelease = false
        gameHoursSinceRoll = 0
        guard let weather = pickAutomatic() else { return }
        beginTransition(to: weather, transition: .instant)
    }

    /// The weathers the current regions and climate may pick, for `Weather.FindWeather`.
    public func candidateWeathers() -> [FormID] {
        WeatherSelection.candidates(
            worldspace: worldspaceFormID, regionIDs: currentRegions, store: store,
            globals: globalResolution
        ).map(\.weather)
    }

    /// Advances the fade and the reroll timer by `elapsedGameHours`, then resolves the
    /// blend at `hour`. A still clock neither fades nor rerolls.
    public func update(hour: Float, elapsedGameHours: Float = 0) {
        let elapsed = elapsedGameHours.isFinite ? max(0, elapsedGameHours) : 0
        let catchesUp = heldGameHours > 0 && transitionProgress < 1
        advanceTransition(gameHours: elapsed + heldGameHours)
        heldGameHours = 0
        gameHoursSinceRoll += elapsed
        gameHoursSinceTransitionStart += elapsed
        // The update that ends an old transition after an interior starts no new weather.
        guard !catchesUp else {
            recomputeResolved(hour: hour)
            return
        }
        expireOverride()
        startWaitingRequest()
        if forced == nil, let interval = rerollInterval, gameHoursSinceRoll >= interval {
            gameHoursSinceRoll = 0
            reroll(startTransition: true)
        }
        recomputeResolved(hour: hour)
    }

    /// Game hours between automatic rerolls under the current climate's volatility; nil
    /// for a volatility of 0, whose weather changes only with the region or a script.
    public var rerollInterval: Float? {
        guard let volatility = climateTiming()?.volatility else { return Self.rerollGameHours }
        guard volatility > 0 else { return nil }
        return Self.rerollGameHours * Self.baseVolatility / Float(volatility)
    }

    // MARK: Transition mechanics

    /// An interior with no sky: the weather and its transition stand still, and the hours
    /// count for the first `update` outside. A requested change with no transition running
    /// is instant. See docs/skyrim/sky/weather.md#after-an-interior-with-no-sky.
    public func holdStill(hour: Float, elapsedGameHours: Float) {
        let elapsed = elapsedGameHours.isFinite ? max(0, elapsedGameHours) : 0
        heldGameHours += elapsed
        gameHoursSinceRoll += elapsed
        gameHoursSinceTransitionStart += elapsed
        if transitionProgress >= 1 {
            startWaitingRequest(.instant, choosing: false)
        }
        recomputeResolved(hour: hour)
    }

    private func advanceTransition(gameHours: Float) {
        guard !transitionsPaused, transitionProgress < 1 else { return }
        let step = transitionGameHours > 0 ? gameHours * transitionSpeed / transitionGameHours : 1
        transitionProgress = simd_clamp(transitionProgress + step, 0, 1)
        if transitionProgress >= 1 {
            fromWeather = toWeather
            transitionSpeed = 1
        }
    }

    func reroll(startTransition: Bool) {
        epoch &+= 1
        guard let next = pickAutomatic() else { return }
        if startTransition {
            beginTransition(to: next, transition: .timed)
        } else {
            fromWeather = next
            toWeather = next
            transitionProgress = 1
        }
    }

    func beginTransition(to weather: FormID, transition: Transition) {
        // Settle any in-flight blend to its current visual before starting the
        // next, so back-to-back changes never pop.
        let source = transitionProgress >= 1 ? toWeather : fromWeather
        switch transition {
        case .instant:
            fromWeather = weather
            toWeather = weather
            transitionProgress = 1
        case .timed:
            guard weather != toWeather || transitionProgress < 1 else { return }
            toWeather = weather
            transitionGameHours = Self.transitionHours(
                delta: store.weather(weather)?.data?.transDelta ?? 0
            )
            fromWeather = source ?? weather
            transitionProgress = source == nil ? 1 : 0
        }
        transitionSpeed = 1
        gameHoursSinceTransitionStart = 0
        heldGameHours = 0
    }

    /// The fade length in game hours for a `WTHR` Trans Delta of 0 to 1.
    static func transitionHours(delta: Float) -> Float {
        transitionMinHours + simd_clamp(delta, 0, 1) * (transitionMaxHours - transitionMinHours)
    }

    func pickAutomatic() -> FormID? {
        let pool = WeatherSelection.candidates(
            worldspace: worldspaceFormID,
            regionIDs: currentRegions,
            store: store,
            globals: globalResolution
        )
        let seed = (UInt64(worldspaceFormID ?? 0) << 32) ^ epoch &* 0x2545_F491_4F6C_DD1D
        return WeatherSelection.pick(from: pool, seed: seed)
    }

    private func recomputeResolved(hour: Float) {
        guard let toWeather, let toRecord = store.weather(toWeather) else {
            resolvedWeather = nil
            return
        }
        let timing = climateTiming()
        let target = ResolvedWeather.resolve(
            toRecord, hour: hour, timing: timing, cloudSpeedMax: cloudSpeedMax
        )
        guard
            transitionProgress < 1,
            let fromWeather,
            let fromRecord = store.weather(fromWeather)
        else {
            resolvedWeather = target
            return
        }
        let source = ResolvedWeather.resolve(
            fromRecord, hour: hour, timing: timing, cloudSpeedMax: cloudSpeedMax
        )
        // Smoothstep the blend factor for an eased cross-fade.
        let time = transitionProgress * transitionProgress * (3 - 2 * transitionProgress)
        resolvedWeather = ResolvedWeather.blend(source, target, time)
    }

    /// Whether the sun-gaze test's hours hold: the climate's sunrise begin to sunset end.
    public func isSunHours(hour: Float) -> Bool {
        TimeOfDayWeights.isSunHours(hour, timing: climateTiming())
    }

    func climateTiming() -> Climate.Timing? {
        climate?.timing
    }

    /// The current worldspace's `CLMT`; nil when it names none.
    public var climate: Climate? {
        guard
            let worldspaceFormID,
            let climateID = store.worldspaceClimate[worldspaceFormID]
        else { return nil }
        return store.climate(climateID)
    }
}
