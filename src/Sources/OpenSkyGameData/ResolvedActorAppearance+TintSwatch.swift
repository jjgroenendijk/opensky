// An NPC tint layer that names a race preset takes that preset's colour
// (docs/skyrim/formats/actors.md#tint-swatches).

public import OpenSkyFormatsESM

nonisolated extension ResolvedActorAppearance {
    /// Each layer whose `TIAS` matches a preset of `masks` takes the colour of that preset's
    /// `TINC`; `TINV` stays. A matched preset with no colour, or one `color` cannot find, keeps
    /// the layer's own colour.
    public func applyingTintSwatches(
        masks: [RaceTintMask], color: (FormID) -> SIMD4<UInt8>?
    ) -> Self {
        var appearance = self
        appearance.tintLayers = tintLayers.map { layer in
            guard
                let swatch = layer.swatch(in: masks),
                let id = swatch.color,
                let rgba = color(id)
            else { return layer }
            var layer = layer
            layer.color = rgba
            return layer
        }
        return appearance
    }
}
