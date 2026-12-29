public import OpenSkyFormatsESM
import OpenSkyGameData
import simd

/// A light the Light archetype placed: on an actor while its effect runs, or at the
/// point an aimed light landed until its duration ends.
nonisolated public struct MagicLight: Equatable, Sendable {
    public enum Anchor: Equatable, Sendable {
        case actor(ReferenceKey)
        case point(SIMD3<Float>)
    }

    /// The `LIGH`.
    public let light: ReferenceKey
    public let anchor: Anchor
    /// The stored effect that holds an actor's light; zero for a point light.
    public let sequence: UInt64
    /// The MGEF whose Hit Effect Art carries an actor's light; nil for a point light.
    public let effect: ReferenceKey?
    public let magnitude: Float
    /// Seconds a point light has left. Nil while an effect holds the light.
    public var remaining: Float?

    public init(
        light: ReferenceKey,
        anchor: Anchor,
        sequence: UInt64 = 0,
        effect: ReferenceKey? = nil,
        magnitude: Float = 0,
        remaining: Float? = nil
    ) {
        self.light = light
        self.anchor = anchor
        self.sequence = sequence
        self.effect = effect
        self.magnitude = magnitude
        self.remaining = remaining
    }

    /// The lights that shine: an actor has one, of the highest magnitude, and the first wins a
    /// tie (docs/skyrim/magic/archetypes.md#light-and-enhance-weapon).
    public static func shining(_ lights: [MagicLight]) -> [MagicLight] {
        var best: [ReferenceKey: Int] = [:]
        for (index, light) in lights.enumerated() {
            guard case let .actor(actor) = light.anchor else { continue }
            if let current = best[actor], lights[current].magnitude >= light.magnitude { continue }
            best[actor] = index
        }
        return lights.enumerated().compactMap { index, light in
            guard case let .actor(actor) = light.anchor else { return light }
            return best[actor] == index ? light : nil
        }
    }
}
