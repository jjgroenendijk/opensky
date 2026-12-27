// How the art of an old weather, or the model of a hazard, ends
// (docs/skyrim/sky/weather-events.md#how-the-effect-stops, docs/skyrim/magic/hazard-looks.md).

/// The end of one model: `StopEffect` once its graph has loaded, then a wait for
/// `EndAnim` of at most 3 s.
nonisolated struct EffectGraphStop {
    static let stopEvent = "StopEffect"
    /// The art goes once more than this has passed since the stop event.
    static let longestWait: Float = 3

    /// Seconds since the stop event; nil until it is sent.
    private var waited: Float?

    /// Steps the stop. True when the art goes now. `raiseStop` sends the event and tells
    /// whether the graph took it.
    mutating func ends(
        after seconds: Float, graph: EffectGraphStatus, raiseStop: () -> Bool
    ) -> Bool {
        if let waited {
            let total = waited + seconds
            self.waited = total
            return graph == .running(ended: true) || total > Self.longestWait
        }
        switch graph {
        case .loading:
            return false
        case .noGraph:
            return true
        case let .running(ended):
            guard raiseStop() else { return true }
            waited = 0
            return ended
        }
    }
}
