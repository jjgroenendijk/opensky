// `Game.ShakeCamera`: a decaying wobble of the eye. The strength and duration
// rule is the game's; the wobble shape and its size are OpenSky's:
// docs/skyrim/camera/kill-cam.md#camera-shake.

import Foundation
public import OpenSkyGameData
import simd

/// The `fCameraShake*` game settings, at their built-in values.
nonisolated public struct CameraShakeSettings: Equatable, Sendable {
    public var distanceFadeStart: Float = 2000
    public var minimumDistance: Float = 300
    public var distanceFadeDelta: Float = 2500
    public var minimumMultiplier: Float = 0
    public var defaultDuration: Float = 1.25

    public init() {}

    public static func resolve(store: GameSettingStore) -> Self {
        var settings = Self()
        store.read("fCameraShakeDistFadeStart", into: &settings, \.distanceFadeStart)
        store.read("fCameraShakeDistMin", into: &settings, \.minimumDistance)
        store.read("fCameraShakeDistFadeDelta", into: &settings, \.distanceFadeDelta)
        store.read("fCameraShakeMultMin", into: &settings, \.minimumMultiplier)
        store.read("fCameraShakeTime", into: &settings, \.defaultDuration)
        return settings
    }
}

nonisolated public struct CameraShake: Equatable, Sendable {
    /// Eye travel at full strength, in game units.
    public static let maximumOffset: Float = 6

    public let strength: Float
    public let duration: Double
    public let startedAt: Double

    /// `strength` is clamped to 0...1; a duration of zero or less uses `fCameraShakeTime`.
    public init(
        strength: Float,
        duration: Double,
        startedAt: Double,
        settings: CameraShakeSettings = CameraShakeSettings()
    ) {
        self.strength = Self.clamped(strength)
        self.duration = duration > 0 ? duration : Double(settings.defaultDuration)
        self.startedAt = startedAt
    }

    /// Strength felt at `distance` from the source. Nil distance means the player is the source.
    /// Example: strength 0.5 at 1500 units gives 0.3.
    public static func strength(
        _ strength: Float,
        atDistance distance: Float?,
        settings: CameraShakeSettings = CameraShakeSettings()
    ) -> Float {
        let strength = clamped(strength)
        guard strength > 0, let distance else { return strength }
        let near = max(settings.distanceFadeStart * strength, settings.minimumDistance)
        if distance <= near { return strength }
        let fade = settings.distanceFadeDelta * strength
        guard fade > 0, distance <= near + fade else { return 0 }
        let felt = strength * (1 - (distance - near) / fade)
        return min(max(felt, settings.minimumMultiplier), 1)
    }

    private static func clamped(_ strength: Float) -> Float {
        min(max(strength.isFinite ? strength : 0, 0), 1)
    }

    public func isFinished(at time: Double) -> Bool {
        time - startedAt >= duration
    }

    /// The eye offset at `time`: three sine waves that fade out over the duration.
    public func offset(at time: Double) -> SIMD3<Float> {
        let elapsed = time - startedAt
        guard elapsed >= 0, elapsed < duration, strength > 0 else { return .zero }
        let fade = Float(1 - elapsed / duration)
        let phase = Float(elapsed) * 2 * .pi
        let wave = SIMD3<Float>(sin(phase * 13), sin(phase * 17 + 1.3), sin(phase * 11 + 2.1) * 0.6)
        return wave * Self.maximumOffset * strength * fade
    }
}
