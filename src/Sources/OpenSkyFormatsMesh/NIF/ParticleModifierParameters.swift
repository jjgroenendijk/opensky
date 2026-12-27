// The parameters of the gravity, drag, rotation, spawn, sub-texture, and
// inherit velocity modifiers. Positions and axes are in the particle system's
// own space. Semantics and their sources: docs/skyrim/formats/nif-particles.md.

import Foundation
public import simd

/// `NiPSysGravityModifier`: a pull along an axis, or towards a point.
nonisolated public struct ParticleGravity: Equatable, Sendable {
    /// nif.xml `ForceType`.
    public enum Force: UInt32, Equatable, Sendable {
        case planar = 0
        case spherical = 1
    }

    /// The gravity object's origin.
    public var position: SIMD3<Float>
    /// Unit length. With `worldAligned`, the axis is in world space.
    public var axis: SIMD3<Float>
    public var decay: Float
    /// The pull as the file stores it; the game multiplies it by `strengthFactor`.
    public var strength: Float
    public var force: Force
    public var turbulence: Float
    public var turbulenceScale: Float
    public var worldAligned: Bool
    /// False when the modifier names no gravity object. It then does nothing.
    public var hasObject = true

    static let strengthFactor: Float = 1.6
    static let turbulenceFactor: Float = 500

    init(
        position: SIMD3<Float>, axis: SIMD3<Float>, decay: Float, strength: Float, force: Force,
        turbulence: Float = 0, turbulenceScale: Float = 1, worldAligned: Bool = false
    ) {
        self.position = position
        self.axis = simd_length_squared(axis) > 0 ? simd_normalize(axis) : .zero
        self.decay = decay
        self.strength = strength
        self.force = force
        self.turbulence = turbulence
        self.turbulenceScale = turbulenceScale
        self.worldAligned = worldAligned
    }

    /// The gravity with `transform` applied. A world aligned axis does not turn.
    public func transformed(by transform: float4x4) -> ParticleGravity {
        var moved = self
        let point = transform * SIMD4(position, 1)
        moved.position = SIMD3(point.x, point.y, point.z)
        if !worldAligned {
            let turned = transform * SIMD4(axis, 0)
            let direction = SIMD3(turned.x, turned.y, turned.z)
            moved.axis = simd_length_squared(direction) > 0 ? simd_normalize(direction) : .zero
        }
        return moved
    }

    /// The gravity in a system drawn at `scale`, whose particles move that much farther.
    public func scaled(by scale: Float) -> ParticleGravity {
        var scaled = self
        scaled.strength *= scale
        scaled.turbulence *= scale
        scaled.decay /= max(scale, .leastNormalMagnitude)
        return scaled
    }

    /// The change in velocity per second at `point`, without turbulence
    /// (docs/skyrim/rendering/particle-motion.md#gravity).
    public func acceleration(at point: SIMD3<Float>) -> SIMD3<Float> {
        guard hasObject else { return .zero }
        let pull = strength * Self.strengthFactor
        let offset = position - point
        switch force {
        case .planar:
            return axis * pull * fade(at: abs(simd_dot(offset, axis)))
        case .spherical:
            let distance = simd_length(offset)
            guard distance > 1e-6 else { return .zero }
            // The game's own quirk: with both, the pull follows the axis.
            let direction = decay > 0 && turbulence > 0 ? axis : offset / distance
            return direction * pull * fade(at: distance)
        }
    }

    /// The most that turbulence changes each axis of the velocity per second.
    public var turbulencePush: Float {
        hasObject ? turbulence * turbulenceScale * Self.turbulenceFactor : 0
    }

    private func fade(at distance: Float) -> Float {
        decay > 0 ? exp(-decay * distance) : 1
    }
}

/// `NiPSysDragModifier`: slows particles near the drag object, along its axis only.
nonisolated public struct ParticleDrag: Equatable, Sendable {
    public var position: SIMD3<Float>
    /// Unit length.
    public var axis: SIMD3<Float>
    /// The share of the speed along the axis lost each thirtieth of a second.
    public var percentage: Float
    /// Full drag within this distance of the object.
    public var range: Float
    /// The distance where the drag has faded to none.
    public var rangeFalloff: Float

    init(
        position: SIMD3<Float>, axis: SIMD3<Float>, percentage: Float, range: Float,
        rangeFalloff: Float
    ) {
        self.position = position
        self.axis = simd_length_squared(axis) > 0 ? simd_normalize(axis) : .zero
        self.percentage = percentage
        self.range = range
        self.rangeFalloff = rangeFalloff
    }

    public func transformed(by transform: float4x4) -> ParticleDrag {
        var moved = self
        let point = transform * SIMD4(position, 1)
        let turned = transform * SIMD4(axis, 0)
        moved.position = SIMD3(point.x, point.y, point.z)
        let direction = SIMD3(turned.x, turned.y, turned.z)
        moved.axis = simd_length_squared(direction) > 0 ? simd_normalize(direction) : .zero
        return moved
    }

    /// The drag in a system drawn at `scale`.
    public func scaled(by scale: Float) -> ParticleDrag {
        var scaled = self
        scaled.range *= scale
        scaled.rangeFalloff *= scale
        return scaled
    }

    /// `velocity` after `deltaTime` seconds at `point`
    /// (docs/skyrim/rendering/particle-motion.md#drag).
    public func slowed(
        _ velocity: SIMD3<Float>, at point: SIMD3<Float>, deltaTime: Float
    ) -> SIMD3<Float> {
        let distance = simd_distance(point, position)
        var share: Float = distance <= range ? 1 : 0
        if distance > range, distance < rangeFalloff {
            share = 1 - (distance - range) / (rangeFalloff - range)
        }
        let loss = simd_clamp(percentage * share * 30 * deltaTime, 0, 1)
        return velocity - axis * (simd_dot(velocity, axis) * loss)
    }
}

/// `NiPSysRotationModifier`: each particle starts at a random angle and spins.
nonisolated public struct ParticleRotation: Equatable, Sendable {
    /// Radians per second.
    public var speed: Float
    public var speedVariation: Float
    public var angle: Float
    public var angleVariation: Float
    /// Half the particles spin the other way.
    public var randomSpeedSign: Bool
    public var randomAxis: Bool
    public var axis: SIMD3<Float>
}

/// `NiPSysSpawnModifier`: new particles born from one that dies or collides.
nonisolated public struct ParticleSpawn: Equatable, Sendable {
    /// How many times a line of particles spawns again; 0 spawns once.
    public var generations: UInt16
    /// The chance, 0 to 1, that a dying particle spawns at all.
    public var percentage: Float
    public var minimumCount: UInt16
    public var maximumCount: UInt16
    /// The share of the parent's speed a child may gain or lose.
    public var speedVariation: Float
    /// Radians a child's direction may turn from the parent's.
    public var directionVariation: Float
    public var lifeSpan: Float
    public var lifeSpanVariation: Float
}

/// `BSPSysSubTexModifier`: each particle plays through the sub-texture frames.
nonisolated public struct ParticleSubTexture: Equatable, Sendable {
    public var startFrame: Float
    /// The first frame is `startFrame` plus up to this many frames, at random.
    public var startFrameFudge: Float
    public var endFrame: Float
    /// Past `endFrame`, playback goes back to here.
    public var loopStartFrame: Float
    public var loopStartFrameFudge: Float
    /// Frames played over the particle's life.
    public var frameCount: Float
    public var frameCountFudge: Float

    /// The frame at `fraction` of the life, for a particle that drew its start, loop start,
    /// and frame count as `drawn.x`, `drawn.y`, and `drawn.z`. The result stays inside
    /// `0 ..< frameTotal`.
    public func frame(at fraction: Float, drawn: SIMD3<Float>, frameTotal: Int) -> Int {
        let (start, loopStart, frames) = (drawn.x, drawn.y, drawn.z)
        guard frameTotal > 0 else { return 0 }
        let last = min(endFrame, Float(frameTotal - 1))
        var frame = start + simd_clamp(fraction, 0, 1) * max(frames, 0)
        if frame >= last + 1 {
            let span = max(last + 1 - loopStart, 1)
            frame = loopStart + (frame - last - 1).truncatingRemainder(dividingBy: span)
        }
        return Int(simd_clamp(frame.rounded(.down), 0, Float(frameTotal - 1)))
    }
}

/// `BSPSysInheritVelocityModifier`: a new particle takes some of its object's velocity.
nonisolated public struct ParticleInheritVelocity: Equatable, Sendable {
    /// Percent, 0 to 100.
    public var chance: Float
    public var multiplier: Float
    public var variation: Float
    /// The inherit object and the nodes above it, lowercased, nearest first. Empty when the
    /// modifier names no object; the particles then take the system's velocity.
    public var objectNodes: [String] = []
    /// The inherit object's origin in the system's space.
    public var objectOrigin = SIMD3<Float>.zero
}
