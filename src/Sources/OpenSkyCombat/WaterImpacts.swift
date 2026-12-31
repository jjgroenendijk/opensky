// What happens where an actor or a loose body meets water: a splash where it enters,
// a splash where an explosion goes off at the surface, and a knockdown in fast water.
// Values in, values out (docs/skyrim/physics/impulses.md#water).

import Foundation
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
public import OpenSkyGameData
import simd

/// One actor or body, as the splash test sees it this frame.
nonisolated public struct WaterSample: Equatable, Sendable {
    public let key: ReferenceKey
    public let position: SIMD3<Float>
    /// Kilograms, or nil for a living actor, which only stirs the water here.
    public let mass: Float?
    /// The surface height here, or nil where there is no water.
    public let waterHeight: Float?
    /// Units a second upward.
    public let verticalSpeed: Float

    public init(
        key: ReferenceKey, position: SIMD3<Float>, mass: Float?, waterHeight: Float?,
        verticalSpeed: Float = 0
    ) {
        self.key = key
        self.position = position
        self.mass = mass
        self.waterHeight = waterHeight
        self.verticalSpeed = verticalSpeed
    }

    var isUnderwater: Bool {
        waterHeight.map { position.z < $0 } ?? false
    }

    /// In the water and less than `wadingDepth` below its surface, so it stirs it.
    var isWading: Bool {
        waterHeight.map { position.z < $0 && position.z > $0 - Self.wadingDepth } ?? false
    }

    /// Feet deeper than this swim under the surface; OpenSky's value.
    static let wadingDepth: Float = 150
}

nonisolated public enum WaterImpacts {
    /// The knockdown speeds are in Havok units per second.
    public static let havokScale = NIFCollisionModel.havokToEngineScale

    /// The splash a body makes: its mass plus `fSplashSoundVelocityMult` times its vertical
    /// speed, times `fSplashSoundOutMult` when it leaves. An actor splashes heavy.
    public static func weight(
        mass: Float?, verticalSpeed: Float = 0, leaving: Bool = false,
        settings: WaterImpactSettings
    ) -> SplashWeight {
        guard let mass else { return .heavy }
        let value = mass + settings.splashVelocityMult * abs(verticalSpeed)
        return weight(ofValue: leaving ? value * settings.splashOutMult : value, settings: settings)
    }

    static func weight(ofValue value: Float, settings: WaterImpactSettings) -> SplashWeight {
        if value > settings.splashSoundHeavy {
            return .heavy
        }
        if value > settings.splashSoundMedium {
            return .medium
        }
        return value > settings.splashSoundLight ? .light : .silent
    }

    /// The particle scale of a splash of `weight`.
    public static func scale(of weight: SplashWeight, settings: WaterImpactSettings) -> Float {
        let scales = settings.splashScales
        return switch weight {
        case .heavy: scales.first ?? 1
        case .medium: scales.count > 1 ? scales[1] : 1
        case .light: scales.count > 2 ? scales[2] : 1
        case .silent: 1
        }
    }

    /// A splash for a blast under water: the surface above it is higher than its centre
    /// plus `fExplosionWaterRadiusRatio` of its radius. Scaled by radius over
    /// `fExplosionSplashRadius`.
    public static func explosionSplash(
        at center: SIMD3<Float>, radius: Float, waterHeight: Float?,
        settings: WaterImpactSettings
    ) -> SplashEvent? {
        guard
            let waterHeight,
            waterHeight > center.z + radius * settings.explosionWaterRadiusRatio
        else { return nil }
        var splash = SplashEvent(
            source: nil, position: SIMD3(center.x, center.y, waterHeight),
            model: settings.explosionSplashModel, weight: .heavy
        )
        splash.scale = settings.explosionSplashRadius > 0
            ? radius / settings.explosionSplashRadius : 1
        splash.kind = .explosion
        return splash
    }

    /// The splash of a cone that passes near the water, of `size` splash value.
    static func coneSplash(
        at position: SIMD3<Float>, size: Float, settings: WaterImpactSettings
    ) -> SplashEvent {
        let weight = weight(ofValue: size, settings: settings)
        var splash = SplashEvent(
            source: nil, position: position, model: settings.splashModel, weight: weight,
            scale: scale(of: weight, settings: settings)
        )
        splash.kind = .cone
        return splash
    }

    /// Whether flowing water of `flowSpeed`, in Havok units per second, knocks down
    /// an actor of RACE `size` (0 small, 1 normal, 2 large, 3 very large).
    public static func knocksDown(
        flowSpeed: Float, raceSize: Int, settings: WaterImpactSettings
    ) -> Bool {
        guard let strong = strongCurrent(raceSize: raceSize, settings: settings), flowSpeed.isFinite
        else { return false }
        return flowSpeed >= strong
    }

    /// `fWaterKnockdownVelocity` times the size factor, Havok units per second.
    public static func strongCurrent(raceSize: Int, settings: WaterImpactSettings) -> Float? {
        let factors = settings.knockdownSizeFactors
        guard !factors.isEmpty, settings.knockdownVelocity > 0 else { return nil }
        return settings.knockdownVelocity * factors[min(max(raceSize, 0), factors.count - 1)]
    }
}

/// Remembers who was under water last frame, so each crossing splashes once, and when
/// the last splash played, so splashes keep `fSplashSoundTimer` apart.
nonisolated public struct SplashTracker: Equatable, Sendable {
    private var underwater: Set<ReferenceKey> = []
    private var seen: Set<ReferenceKey> = []
    private var sinceSplash: Float = .infinity

    public init() {}

    /// The splashes of the samples that crossed the surface since the last call. A key
    /// seen for the first time never splashes: it may have loaded in the water.
    public mutating func update(
        _ samples: [WaterSample], deltaTime: Float = 0, settings: WaterImpactSettings
    ) -> [SplashEvent] {
        sinceSplash += max(deltaTime, 0)
        var events: [SplashEvent] = []
        var nowUnder: Set<ReferenceKey> = []
        for sample in samples {
            let under = sample.isUnderwater
            if under {
                nowUnder.insert(sample.key)
            }
            let wasUnder = underwater.contains(sample.key)
            guard
                under != wasUnder, seen.contains(sample.key), let height = sample.waterHeight,
                abs(sample.verticalSpeed) >= 0.001 || sample.mass == nil,
                sinceSplash >= settings.splashTimer
            else { continue }
            let weight = WaterImpacts.weight(
                mass: sample.mass, verticalSpeed: sample.verticalSpeed, leaving: !under,
                settings: settings
            )
            guard under || (sample.mass != nil && weight != .silent) else { continue }
            var event = SplashEvent(
                source: sample.key,
                position: SIMD3(sample.position.x, sample.position.y, height),
                model: settings.splashModel, weight: weight
            )
            event.scale = WaterImpacts.scale(of: weight, settings: settings)
            events.append(event)
            sinceSplash = 0
        }
        underwater = nowUnder
        seen = Set(samples.map(\.key))
        return events
    }
}

nonisolated extension WaterImpactSettings {
    public static func resolve(store: GameSettingStore, text: GameTextResolver) -> Self {
        var settings = vanilla
        store.read("sSplashParticles", into: &settings, \.splashModel, text: text)
        store.read("sExplosionSplashParticles", into: &settings, \.explosionSplashModel, text: text)
        let fields: [(String, WritableKeyPath<Self, Float>)] = [
            ("fSplashSoundLight", \.splashSoundLight),
            ("fSplashSoundMedium", \.splashSoundMedium),
            ("fSplashSoundHeavy", \.splashSoundHeavy),
            ("fSplashSoundVelocityMult", \.splashVelocityMult),
            ("fSplashSoundOutMult", \.splashOutMult),
            ("fSplashSoundTimer", \.splashTimer),
            ("fSplashScale1", \.splashScales[0]),
            ("fSplashScale2", \.splashScales[1]),
            ("fSplashScale3", \.splashScales[2]),
            ("fExplosionSplashRadius", \.explosionSplashRadius),
            ("fExplosionWaterRadiusRatio", \.explosionWaterRadiusRatio),
            ("fWaterKnockdownVelocity", \.knockdownVelocity),
            ("fWaterKnockdownSizeSmall", \.knockdownSizeFactors[0]),
            ("fWaterKnockdownSizeNormal", \.knockdownSizeFactors[1]),
            ("fWaterKnockdownSizeLarge", \.knockdownSizeFactors[2]),
            ("fWaterKnockdownSizeVeryLarge", \.knockdownSizeFactors[3])
        ]
        for (editorID, keyPath) in fields {
            store.read(editorID, into: &settings, keyPath)
        }
        return settings
    }
}
