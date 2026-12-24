// How see-through each loaded sky static is (docs/skyrim/sky/weather-events.md#sky-statics).

public import OpenSkyFormatsESM

/// Keeps the material alpha each sky static was last given. During a transition only a fade
/// between 0 and 1 writes it, so the alpha of the last step stays when the transition ends.
nonisolated public struct SkyStaticFades: Sendable {
    /// Below this fade the reference is hidden.
    public static let hiddenBelow: Float = 0.01

    private var alphas: [UInt32: Float] = [:]
    private var lastWeather: FormID?

    public init() {}

    /// How much of each reference is gone, 0 to 1, where 1 is hidden. Whole ones are left out.
    /// `fade` gives how far a base shows under the current weathers.
    public mutating func update(
        references: [UInt32: FormID], weather: FormID?, outgoing: FormID?,
        fade: (FormID) -> Float
    ) -> [UInt32: Float] {
        let isSetDirectly = outgoing == nil && weather != lastWeather
        lastWeather = weather
        var kept: [UInt32: Float] = [:]
        var gone: [UInt32: Float] = [:]
        for (reference, base) in references {
            let fade = fade(base)
            let writes = isSetDirectly || (fade > 0 && fade < 1)
            let alpha = writes ? fade : alphas[reference] ?? fade
            kept[reference] = alpha
            if fade < Self.hiddenBelow {
                gone[reference] = 1
            } else if alpha < 1 {
                gone[reference] = 1 - alpha
            }
        }
        alphas = kept
        return gone
    }
}
