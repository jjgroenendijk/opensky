// The weather's sounds, thunder, and lightning flash each frame
// (docs/skyrim/sky/weather-events.md#thunder-and-lightning).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyWeather
import OpenSkyWorldInterface

extension GameSession.WeatherSteps {
    /// Mixes the sounds of both weathers, rolls thunder, and lights the colours a flash
    /// reaches. Sounds play in the sky dome and full sky modes only.
    func updateWeatherAudio(deltaTime: Float, weather: WeatherSystem) {
        var state = session.sky.weatherAudio
        defer { session.sky.weatherAudio = state }
        let director = session.audio.soundDirector
        let mode = session.sky.skyMode
        if state.skyMode != mode.rawValue {
            state.skyMode = mode.rawValue
            state.flash.reset()
            director?.stopWeatherSounds()
        }
        guard mode != .none else {
            session.sky.weatherEffects = []
            state.levels = []
            director?.updateWeatherLoops([])
            return
        }
        let store = weather.store
        session.sky.weatherEffects = WeatherEffectPlan.wanted(
            new: weather.currentWeatherID.flatMap(store.weather),
            old: weather.outgoingWeatherID.flatMap(store.weather),
            progress: weather.transitionFraction, fullSky: mode == .full
        )
        state.levels = WeatherSoundMix.levels(
            new: weather.currentWeatherID.flatMap(store.weather).map(WeatherSoundSide.init),
            old: weather.outgoingWeatherID.flatMap(store.weather).map(WeatherSoundSide.init),
            progress: weather.transitionFraction
        )
        state.flash.advance(seconds: deltaTime)
        let strikes = state.thunder.advance(
            seconds: deltaTime, levels: state.levels, playing: director?.playingThunder ?? []
        )
        for strike in strikes {
            state.flash.strike()
            state.strikes += 1
            state.lastStrike = strike.sound
            director?.playThunder(strike)
        }
        director?.updateWeatherLoops(state.levels)
        let cap = weather.currentWeatherID.flatMap(store.weather)?.data?.lightningColor
        guard state.flash.strength > 0, let cap else { return }
        lightFlash(state.flash, cap: cap, settled: weather.outgoingWeatherID == nil)
    }

    private func lightFlash(_ flash: LightningFlash, cap: SIMD3<Float>, settled: Bool) {
        var emittance = session.renderer.regionEmittance
        emittance.colours = emittance.colours.mapValues {
            flash.lit($0, factor: LightningFlash.directional, cap: cap)
        }
        session.renderer.regionEmittance = emittance
        guard settled, var resolved = session.sky.currentResolvedWeather else { return }
        resolved.sunlightColor = flash.lit(
            resolved.sunlightColor, factor: LightningFlash.directional, cap: cap
        )
        resolved.ambientColor = flash.lit(
            resolved.ambientColor, factor: LightningFlash.ambient, cap: cap
        )
        if !resolved.clouds.isEmpty {
            resolved.clouds[0].color = flash.lit(resolved.clouds[0].color, factor: 1, cap: cap)
        }
        session.sky.currentResolvedWeather = resolved
    }
}

extension GameSession.WeatherSteps {
    /// Fades each loaded sky static by its weathers; below 0.01 it is hidden.
    func updateSkyStatics(weather: WeatherSystem) {
        guard
            session.sky.skyMode != .none,
            !session.sky.skyStaticReferences.isEmpty
        else {
            if !session.instancePoses.skyStaticFades.isEmpty {
                session.instancePoses.skyStaticFades = [:]
            }
            return
        }
        var fades: [UInt32: Float] = [:]
        var byBase: [FormID: Float] = [:]
        for (reference, base) in session.sky.skyStaticReferences {
            let fade = byBase[base] ?? weather.skyStaticFade(of: base)
            byBase[base] = fade
            if fade < 1 {
                fades[reference] = fade < Self.skyStaticHiddenBelow ? 1 : 1 - fade
            }
        }
        session.instancePoses.skyStaticFades = fades
    }

    static let skyStaticHiddenBelow: Float = 0.01
}
