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
                let isHandled = posing?.raise(Self.stopEvent, onEffect: id) == true
                visualEffects.end(id, after: isHandled ? Self.stopSeconds : 0)
            }
            return !ids.isEmpty
        }
        return visualEffects.attach(art, to: anchor, cause: .weather, duration: nil) != nil
    }

    private static let stopEvent = "StopEffect"
    /// How long the art stays once its graph has taken the stop event.
    private static let stopSeconds: Float = 3
}
