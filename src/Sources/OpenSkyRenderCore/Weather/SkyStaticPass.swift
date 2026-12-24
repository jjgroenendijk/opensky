// Which pass draws a shape that fades by its material alpha, such as a sky static
// (docs/skyrim/sky/weather-events.md#sky-statics) or debris.

/// The fade is the material alpha: a whole shape draws in its own pass, a fading
/// one in the blended pass, and a hidden one in none.
nonisolated public enum SkyStaticPass {
    /// `fade` is how much is gone: 0 whole, 1 hidden. `changesPass` is false for a shape that
    /// blends at full alpha already.
    public static func draws(fade: Float, changesPass: Bool, inBlendedPass: Bool) -> Bool {
        guard fade < 1 else { return false }
        return !changesPass || (fade > 0) == inBlendedPass
    }
}

/// Debris fades by its material alpha (docs/skyrim/formats/explosions.md#debr).
nonisolated public enum MaterialAlphaFade {
    /// The share of a material's alpha that a `fade` takes away, 0 to 1. The fade only lowers
    /// the alpha: a material that is more transparent already loses nothing.
    public static func lost(fade: Float, materialAlpha: Float) -> Float {
        guard fade > 0 else { return 0 }
        let opacity = max(1 - fade, 0)
        guard opacity < materialAlpha else { return 0 }
        return 1 - opacity / materialAlpha
    }
}
