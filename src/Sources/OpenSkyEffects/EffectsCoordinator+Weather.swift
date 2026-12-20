// The weather's visual effect, shown at the camera
// (docs/skyrim/sky/weather-events.md#weather-visual-effect).

public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRendering

extension EffectsCoordinator {
    /// Shows or hides a weather's `NNAM`: only its art plays, at the camera, turning with
    /// it only with `RFCT` flag 0x04 (docs/skyrim/sky/weather-events.md#weather-visual-effect).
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
        guard shown else { return visualEffects.detach(art, from: anchor) > 0 }
        return visualEffects.attach(art, to: anchor, cause: .weather, duration: nil) != nil
    }
}
