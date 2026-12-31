// How much an invisible actor bends the light, which changes only as its Invisibility effects
// start and end (docs/skyrim/camera/actor-camera-fade.md#refraction).

public import OpenSkyGameData
import simd

nonisolated public struct InvisibilityRefraction: Equatable, Sendable {
    /// `fInvisibilityMaxRefraction` in `Skyrim.esm`.
    public static let vanillaMaximum: Float = 0.5
    /// A game setting's built-in value that no vanilla plugin sets.
    private static let least: Float = 0.01

    /// Above 0 to 1; nil draws the actor as usual.
    public private(set) var strength: Float?
    private var running: Set<UInt64>

    /// An actor seen for the first time, such as after a load. `effects` says of each
    /// Invisibility effect whether it runs; one held back by its conditions counts here too.
    public init(effects: [UInt64: Bool], invisibility: Float, maximum: Float) {
        running = Self.running(effects)
        if !effects.isEmpty, invisibility > 0 {
            strength = Self.strength(invisibility: invisibility, maximum: maximum)
        }
    }

    private static func running(_ effects: [UInt64: Bool]) -> Set<UInt64> {
        Set(effects.filter(\.value).keys)
    }

    /// An effect that its conditions hold back counts as one that ended.
    public mutating func follow(
        effects: [UInt64: Bool], invisibility: Float, maximum: Float
    ) {
        let now = Self.running(effects)
        guard now != running else { return }
        let hasStart = !now.isSubset(of: running)
        running = now
        if hasStart {
            strength = Self.strength(invisibility: invisibility, maximum: maximum)
        } else if invisibility > 0 {
            // The game divides the value by 100 once too often here.
            strength = Self.strength(invisibility: invisibility / 100, maximum: maximum)
        } else {
            strength = nil
        }
    }

    static func strength(invisibility: Float, maximum: Float) -> Float? {
        let shown = 1 - simd_clamp(invisibility, 0, 100) / 100
        let strength = least + (maximum - least) * shown
        return strength > 0 ? min(strength, 1) : nil
    }

    public static func maximum(store: GameSettingStore) -> Float {
        var maximum = vanillaMaximum
        store.read("fInvisibilityMaxRefraction", into: &maximum, \.self)
        return maximum
    }
}
