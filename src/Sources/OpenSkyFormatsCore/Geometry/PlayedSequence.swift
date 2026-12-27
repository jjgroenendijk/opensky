/// A mesh sequence an animation graph plays, with the weight its generator gives it.
/// See docs/skyrim/animation/object-animation.md#blended-sequences.
nonisolated public struct PlayedSequence: Equatable, Sendable {
    public let name: String
    /// 0 to 1.
    public let weight: Float

    public init(name: String, weight: Float = 1) {
        self.name = name
        self.weight = min(max(weight, 0), 1)
    }
}

/// The value several running sequences give one target.
nonisolated public enum SequenceMix {
    /// The share of each writer of one target: full for a lone writer, whatever its weight.
    /// Nil when no writer has a weight, so nothing is written.
    public static func shares(_ weights: [Float]) -> [Float]? {
        guard weights.count != 1 else { return [1] }
        let sum = weights.reduce(0, +)
        return sum > 0 ? weights.map { $0 / sum } : nil
    }

    /// The weighted mean of the values that are there.
    public static func mean(_ values: [(value: Float, weight: Float)]) -> Float? {
        shares(values.map(\.weight)).map { shares in
            zip(values, shares).reduce(0) { $0 + $1.0.value * $1.1 }
        }
    }

    /// Yes from a weighted mean of 0.5 up.
    public static func isOn(_ values: [(value: Bool, weight: Float)]) -> Bool? {
        guard !values.isEmpty else { return nil }
        return mean(values.map { ($0.value ? 1 : 0, $0.weight) }).map { $0 >= 0.5 }
    }
}
