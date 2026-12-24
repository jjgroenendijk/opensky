// How lit a target is: the scene light at the middle of its body, kept for a moment, and
// what detection and `GetLightLevel` make of it.
// See docs/skyrim/ai/detection.md#light-level.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyPerceptionInterface
import OpenSkyPhysics
import simd

/// One point light as the light sample reads it.
nonisolated public struct DetectionPointLight: Equatable, Sendable {
    public let position: SIMD3<Float>
    public let radius: Float
    /// Linear colour times intensity.
    public let colour: SIMD3<Float>

    public init(position: SIMD3<Float>, radius: Float, colour: SIMD3<Float>) {
        self.position = position
        self.radius = radius
        self.colour = colour
    }
}

/// The light around one target, before it becomes a level.
nonisolated public struct DetectionLightSample: Equatable, Sendable {
    public let ambient: SIMD3<Float>
    /// The sun outdoors, or the cell's directional light indoors.
    public let directional: SIMD3<Float>
    public let pointLights: [DetectionPointLight]

    /// A total linear light of 1 is this light level.
    static let levelScale: Float = 100

    public init(
        ambient: SIMD3<Float>,
        directional: SIMD3<Float>,
        pointLights: [DetectionPointLight]
    ) {
        self.ambient = ambient
        self.directional = directional
        self.pointLights = pointLights
    }

    /// The total light at `position` as a level, not yet a whole number. Every light adds
    /// the plain average of its channels, a point light times `1 - (d / r)^2`, with no
    /// shadow test and no facing term.
    public func level(at position: SIMD3<Float>) -> Float {
        var total = Self.average(ambient) + Self.average(directional)
        for light in pointLights where light.radius > 0 {
            let share = simd_distance(light.position, position) / light.radius
            total += Self.average(light.colour) * max(0, 1 - share * share)
        }
        return total.isFinite ? max(total, 0) * Self.levelScale : 0
    }

    private static func average(_ colour: SIMD3<Float>) -> Float {
        (colour.x + colour.y + colour.z) / 3
    }
}

/// The light level each actor had when it was last sampled.
nonisolated public struct DetectionLightCache: Equatable, Sendable {
    /// The least time between two samples of the player, and of any other actor.
    static let playerSeconds: Float = 0.5
    static let actorSeconds: Float = 2

    private struct Entry: Equatable {
        let level: Float
        let time: Float
    }

    private var entries: [ReferenceKey: Entry] = [:]

    public init() {}

    /// The level of `actor`, sampled again when the last sample is old enough or lies
    /// ahead of `now`, as after a load.
    public mutating func level(
        of actor: ReferenceKey, at now: Float, sample: () -> Float
    ) -> Float {
        let wait = actor == .player ? Self.playerSeconds : Self.actorSeconds
        if let entry = entries[actor], now >= entry.time, now - entry.time < wait {
            return entry.level
        }
        let level = sample()
        entries[actor] = Entry(level: level, time: now)
        return level
    }
}

/// How a cached light level turns into the numbers detection and scripts use.
nonisolated public enum DetectionLightRule: Sendable {
    /// What an observer with Night Eye multiplies the level by.
    static let nightEyeFactor: Float = 3

    /// The offset that comes off a level: indoors `iLightLevelInteriorMod`, or `cap`, 100
    /// times the largest channel of the cell's ambient colour, when that is smaller.
    public static func offset(
        isExterior: Bool, cap: Float, settings: DetectionSettings
    ) -> Float {
        guard !isExterior else { return 0 }
        let cap = cap.isNaN ? .infinity : max(0, cap)
        return min(settings.lightLevelInteriorMod.value, cap.rounded(.towardZero))
    }

    /// The level before the Mod Detection Light perks: a whole number, times 3 for Night
    /// Eye, less the offset, held in 0...`iLightLevelMax`.
    public static func adjusted(
        _ cached: Float, hasNightEye: Bool, offset: Float, settings: DetectionSettings
    ) -> Float {
        let whole = cached.isFinite ? cached.rounded(.towardZero) : 0
        return held(whole * (hasNightEye ? nightEyeFactor : 1) - offset, settings: settings)
    }

    /// What `GetLightLevel` returns: no Night Eye, perk, rounding, or constant.
    public static func scriptLevel(
        _ cached: Float, isExterior: Bool, cap: Float, settings: DetectionSettings
    ) -> Float {
        let level = held(
            cached - offset(isExterior: isExterior, cap: cap, settings: settings),
            settings: settings
        )
        return level * multiplier(isExterior: isExterior, settings: settings)
    }

    /// `fSneakLightMult` indoors and `fSneakLightExteriorMult` outdoors.
    static func multiplier(isExterior: Bool, settings: DetectionSettings) -> Float {
        isExterior ? settings.lightExteriorMult.value : settings.lightMult.value
    }

    private static func held(_ level: Float, settings: DetectionSettings) -> Float {
        min(max(0, level.isFinite ? level : 0), max(0, settings.lightLevelMax.value))
    }
}
