// The weather's visual effect, shown at the camera
// (docs/skyrim/sky/weather-events.md#weather-visual-effect).

public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRendering

extension EffectsCoordinator {
    /// Shows or hides a weather's `NNAM`: only its art plays, at the camera, turning with
    /// it only with `RFCT` flag 0x04. To hide it, its graph gets `StopEffect` and time to
    /// play its end (docs/skyrim/sky/weather-events.md#weather-visual-effect).
    @discardableResult
    public func showWeatherEffect(_ effect: FormID, shown: Bool) -> Bool {
        guard
            let key = records.resolve(effect, fromPlugin: FormIDResolver.loadOrderSpaceName),
            let spec = records.visualEffectSpec(key), spec.artModel != nil
        else { return false }
        let art = VisualEffectSpec(
            name: spec.name, artModel: spec.artModel, membrane: nil, attachesToCamera: true,
            inheritsRotation: spec.inheritsRotation
        )
        let anchor = EffectAnchor.point(.zero)
        guard shown else {
            let ids = visualEffects.lasting(art, on: anchor)
            for id in ids {
                // No longer lasting, so the same weather starts a new one beside it.
                visualEffects.end(id, after: .infinity)
                weatherStops[id] = WeatherEffectStop()
            }
            stepWeatherStops(0)
            return !ids.isEmpty
        }
        return visualEffects.attach(art, to: anchor, cause: .weather, duration: nil) != nil
    }

    /// Removes the running and the ending weather effects at once, as the load of a save does.
    public func removeWeatherEffects() {
        weatherStops = [:]
        removeAll(cause: .weather)
    }

    /// Steps the effects whose weather let them go, and removes the ones that end.
    func stepWeatherStops(_ seconds: Float) {
        for (id, stop) in weatherStops {
            var stop = stop
            guard
                let instance = visualEffects.instances.first(where: { $0.id == id }),
                let model = instance.spec.artModel
            else {
                weatherStops[id] = nil
                continue
            }
            let ends = stop.ends(
                after: seconds, graph: posing?.graphStatus(ofEffect: id, model: model) ?? .noGraph
            ) {
                posing?.raise(WeatherEffectStop.stopEvent, onEffect: id) ?? false
            }
            weatherStops[id] = ends ? nil : stop
            if ends {
                visualEffects.end(id)
            }
        }
    }
}
