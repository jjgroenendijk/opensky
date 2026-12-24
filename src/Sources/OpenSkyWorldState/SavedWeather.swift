// The weather of a save (docs/skyrim/formats/ess.md#weather-table).

/// `Form` is a reference key in a save file and a form ID in the session.
nonisolated public struct SavedWeather<Form: Equatable & Sendable>: Equatable, Sendable {
    public var weather: Form?
    /// Nil outside a transition.
    public var previous: Form?
    /// The weather the place picked, or a script asked for without the override.
    public var chosen: Form?
    public var override: Form?
    /// The region that picked the weather.
    public var region: Form?
    public var worldspace: Form?
    /// Game hours since the weather started.
    public var age: Float
    /// How far the transition from `previous` has gone, 0 to 1.
    public var progress: Float
    /// A script asked for a faster transition.
    public var isAccelerated: Bool

    public init(weather: Form?, age: Float, progress: Float, isAccelerated: Bool) {
        self.weather = weather
        self.age = age
        self.progress = progress
        self.isAccelerated = isAccelerated
    }

    /// The same weather with every form changed; a form without an answer becomes empty.
    public func mapped<Other>(_ change: (Form) -> Other?) -> SavedWeather<Other> {
        var result = SavedWeather<Other>(
            weather: weather.flatMap(change), age: age, progress: progress,
            isAccelerated: isAccelerated
        )
        result.previous = previous.flatMap(change)
        result.chosen = chosen.flatMap(change)
        result.override = override.flatMap(change)
        result.region = region.flatMap(change)
        result.worldspace = worldspace.flatMap(change)
        return result
    }
}
