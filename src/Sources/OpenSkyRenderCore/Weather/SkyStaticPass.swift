// Which pass draws a sky static's shape (docs/skyrim/sky/weather-events.md#sky-statics).

/// A sky static's fade is its material alpha: a whole shape draws in its own pass, a fading
/// one in the blended pass, and a hidden one in none.
nonisolated public enum SkyStaticPass {
    /// `fade` is how much is gone: 0 whole, 1 hidden. `changesPass` is false for a shape that
    /// blends at full alpha already.
    public static func draws(fade: Float, changesPass: Bool, inBlendedPass: Bool) -> Bool {
        guard fade < 1 else { return false }
        return !changesPass || (fade > 0) == inBlendedPass
    }
}
