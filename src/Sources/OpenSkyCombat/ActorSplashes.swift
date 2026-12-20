// The splash a living actor makes when it falls into water: a humanoid sound whose volume
// follows the fall speed, and a sound and particles by the actor's size. Values in, values out
// (docs/skyrim/world/walk-mode.md#other-water-reactions).

public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

/// One living actor, as the fall-in test sees it this frame.
nonisolated public struct ActorWaterSample: Equatable, Sendable {
    public let key: ReferenceKey
    public let feet: SIMD3<Float>
    /// The surface height here, or nil where there is no water.
    public let waterHeight: Float?
    public let body: ActorSplashBody

    public init(
        key: ReferenceKey, feet: SIMD3<Float>, waterHeight: Float?, body: ActorSplashBody
    ) {
        self.key = key
        self.feet = feet
        self.waterHeight = waterHeight
        self.body = body
    }
}

/// What the fall-in test needs of an actor's body.
nonisolated public struct ActorSplashBody: Equatable, Sendable {
    /// Its height, for the submerged share.
    public var height: Float
    /// The radius of its world bound, which picks the splash size.
    public var boundRadius: Float
    public var isAirborne: Bool
    public var walksOnWater: Bool

    public init(height: Float, boundRadius: Float, isAirborne: Bool, walksOnWater: Bool = false) {
        self.height = height
        self.boundRadius = boundRadius
        self.isAirborne = isAirborne
        self.walksOnWater = walksOnWater
    }
}

/// Remembers each actor's last height, its time in the air, and whether it dried since its
/// last splash, so each fall into water splashes once.
nonisolated public struct ActorSplashTracker: Equatable, Sendable {
    /// A share of the body this wet or more counts as wet.
    static let wetShare: Float = 0.01
    /// At this share or deeper the actor no longer splashes.
    static let deepShare: Float = 0.7
    static let airSeconds: Float = 0.5
    /// Falling faster than this many Havok units a second.
    static let fallSpeed: Float = 1
    /// The humanoid sound reaches full volume at 1 / this Havok units a second.
    static let volumePerSpeed: Float = 0.02
    /// A bound radius at or below this plays no size sound.
    static let silentSize: Float = 5

    private struct Track: Equatable, Sendable {
        var feetHeight: Float
        var airSeconds: Float = 0
        var dried: Bool
    }

    private var tracks: [ReferenceKey: Track] = [:]

    public init() {}

    /// The splashes of the actors that fell into water since the last call. An actor seen for
    /// the first time has no speed yet, so it never splashes.
    public mutating func update(
        _ samples: [ActorWaterSample], deltaTime: Float, settings: WaterImpactSettings
    ) -> [ActorSplash] {
        var splashes: [ActorSplash] = []
        var next: [ReferenceKey: Track] = [:]
        for sample in samples {
            let share = sample.waterHeight.map {
                SwimRule.submersion(
                    surface: $0, feetHeight: sample.feet.z, bodyHeight: sample.body.height
                )
            } ?? 0
            guard var track = tracks[sample.key] else {
                next[sample.key] = Track(feetHeight: sample.feet.z, dried: share < Self.wetShare)
                continue
            }
            let speed = deltaTime > 0 ? (sample.feet.z - track.feetHeight) / deltaTime : 0
            track.feetHeight = sample.feet.z
            track.airSeconds = sample.body.isAirborne ? track.airSeconds + max(deltaTime, 0) : 0
            if share < Self.wetShare {
                track.dried = true
            }
            let fall = -speed / WaterImpacts.havokScale
            if
                track.dried, !sample.body.walksOnWater, let height = sample.waterHeight,
                share >= Self.wetShare, share < Self.deepShare,
                track.airSeconds > Self.airSeconds, fall > Self.fallSpeed
            {
                track.dried = false
                splashes.append(Self.splash(
                    sample, waterHeight: height, fall: fall, settings: settings
                ))
            }
            next[sample.key] = track
        }
        tracks = next
        return splashes
    }

    private static func splash(
        _ sample: ActorWaterSample, waterHeight: Float, fall: Float, settings: WaterImpactSettings
    ) -> ActorSplash {
        let weight = weight(boundRadius: sample.body.boundRadius, settings: settings)
        let loudness = min(volumePerSpeed * fall, 1)
        return ActorSplash(
            source: sample.key,
            surface: SIMD3(sample.feet.x, sample.feet.y, waterHeight),
            feet: sample.feet,
            model: settings.splashModel,
            humanoidVolume: loudness * loudness * loudness,
            weight: weight,
            scale: weight == .silent ? 1 : WaterImpacts.scale(of: weight, settings: settings)
        )
    }

    /// The size splash of an actor whose world bound has `boundRadius`.
    static func weight(boundRadius: Float, settings: WaterImpactSettings) -> SplashWeight {
        if boundRadius > settings.splashSoundHeavy {
            return .heavy
        }
        if boundRadius > settings.splashSoundMedium {
            return .medium
        }
        return boundRadius > silentSize ? .light : .silent
    }
}
