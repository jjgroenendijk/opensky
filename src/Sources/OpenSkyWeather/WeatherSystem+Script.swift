// What Papyrus `Weather.ForceActive`, `SetActive`, and `ReleaseOverride` ask of the weather
// runtime: the override slot, a waiting base request, and the override's expiry
// (docs/skyrim/sky/weather.md#scripts).

public import OpenSkyFormatsESM
import OpenSkyWorldInterface

nonisolated extension WeatherSystem {
    /// `Weather.ForceActive`: puts `weather` in at once and drops every waiting request.
    /// With `override` it fills the override slot; without, it clears the override.
    public func scriptForce(_ weather: FormID, override: Bool) {
        pendingBaseWeather = nil
        choosesAfterRelease = false
        forced = override ? weather : nil
        overrideExpires = override
        gameHoursSinceRoll = 0
        beginTransition(to: weather, transition: .instant)
    }

    /// `Weather.SetActive`: records the request, which starts on the next update with no
    /// transition running. With `accelerate`, a running transition finishes faster.
    public func scriptSet(_ weather: FormID, override: Bool, accelerate: Bool) {
        guard toWeather != nil else {
            scriptForce(weather, override: override)
            return
        }
        if accelerate, transitionProgress < 1, transitionSpeed == 1 {
            transitionSpeed = max(transitionAcceleration, 0) + 1
        }
        if override {
            forced = weather
            overrideExpires = true
            choosesAfterRelease = false
        } else {
            pendingBaseWeather = weather
        }
    }

    /// `Weather.ReleaseOverride`: the next free update chooses a weather again.
    public func scriptReleaseOverride() {
        forced = nil
        overrideExpires = false
        choosesAfterRelease = true
    }

    /// Game hours a script override holds since the last transition started.
    public var overrideHoldHours: Float? {
        guard let volatility = climateTiming()?.volatility else { return nil }
        return 1 + 22 * Float(255 - min(max(volatility, 0), 255)) / 255
    }

    func expireOverride() {
        guard
            overrideExpires, forced != nil, let hold = overrideHoldHours,
            gameHoursSinceTransitionStart > hold
        else { return }
        forced = nil
        overrideExpires = false
        choosesAfterRelease = true
    }

    /// Starts the target once no transition runs: the override, else a waiting base request,
    /// else a new choice after a release, which a sky with no weather choice leaves out.
    func startWaitingRequest(
        _ transition: WeatherTransition = .timed, choosing: Bool = true
    ) {
        guard transitionProgress >= 1 else { return }
        if let forced {
            if forced != toWeather {
                beginTransition(to: forced, transition: transition)
            }
        } else if let base = pendingBaseWeather {
            pendingBaseWeather = nil
            gameHoursSinceRoll = 0
            if base != toWeather {
                beginTransition(to: base, transition: transition)
            }
        } else if choosing, choosesAfterRelease {
            choosesAfterRelease = false
            gameHoursSinceRoll = 0
            reroll(startTransition: true)
        }
    }
}
