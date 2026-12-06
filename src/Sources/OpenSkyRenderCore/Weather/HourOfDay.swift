nonisolated enum HourOfDay {
    /// `hour` moved into 0..<24; a non-finite hour reads as midnight.
    static func wrap(_ hour: Float) -> Float {
        guard hour.isFinite else { return 0 }
        let wrapped = hour.truncatingRemainder(dividingBy: 24)
        return wrapped < 0 ? wrapped + 24 : wrapped
    }
}
