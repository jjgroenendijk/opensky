// The particle half of an `EFSH` effect shader: what each particle does over its life, and how
// many live at once (docs/skyrim/formats/effect-shaders.md#how-the-game-emits-particles).

public import OpenSkyFormatsESM
import simd

/// One colour key of a particle: linear RGB, alpha, and the share of the life it applies at.
nonisolated public struct ParticleColorKey: Equatable, Sendable {
    public var color: SIMD3<Float>
    public var alpha: Float
    public var time: Float
}

/// The animated-particle frame members (flag 0x8000).
nonisolated public struct ParticleFrames: Equatable, Sendable {
    public var start: Float = 0
    public var startVariation: Float = 0
    public var end: Float = 0
    public var loopStart: Float = 0
    public var loopStartVariation: Float = 0
    public var count: Float = 0
    public var countVariation: Float = 0
}

/// A count that rises over the ramp-up time to the full count, holds, then falls over the
/// ramp-down time to the persistent count, the shape of the membrane alpha curves.
nonisolated public struct ParticleBirthCurve: Equatable, Sendable {
    public var rampUp: Float = 0
    public var full: Float = 0
    public var rampDown: Float = 0
    public var fullCount: Float = 0
    public var persistentCount: Float = 0

    public func count(at age: Float) -> Float {
        let age = max(age.isFinite ? age : 0, 0)
        if age < rampUp {
            return fullCount * age / rampUp
        }
        if age < rampUp + full {
            return fullCount
        }
        let fall = age - rampUp - full
        guard rampDown > 0, fall < rampDown else { return persistentCount }
        return fullCount + (persistentCount - fullCount) * fall / rampDown
    }
}

nonisolated public struct EffectShaderParticleLook: Equatable, Sendable {
    /// Particles in one emitter block.
    public static let emitterSize = 78
    /// The colour scale the game multiplies every particle colour by.
    public static let colorScaleFactor: Float = 0.8333

    /// `ICO2` and `NAM9`, relative to `textures\`.
    public var texture: String
    public var paletteTexture: String?
    /// Flags 0x10000 and 0x20000.
    public var paletteColor = false
    public var paletteAlpha = false
    /// The birth curve: a count that rises, holds, and falls to the persistent count.
    public var birth = ParticleBirthCurve()
    public var lifetime: Float = 1
    public var lifetimeVariance: Float = 0
    public var speedAlongNormal: Float = 0
    public var accelerationAlongNormal: Float = 0
    public var speedVariance: Float = 0
    public var initialVelocity: SIMD3<Float> = .zero
    public var acceleration: SIMD3<Float> = .zero
    /// Degrees, and degrees per second.
    public var rotation: Float = 0
    public var rotationVariance: Float = 0
    public var rotationSpeed: Float = 0
    public var rotationSpeedVariance: Float = 0
    /// Scale keys 1 and 2 (x) with their times (y), as shares of the life.
    public var scaleKey1 = SIMD2<Float>(1, 0)
    public var scaleKey2 = SIMD2<Float>(1, 1)
    public var colorKeys: [ParticleColorKey] = []
    public var colorScale: Float = 1
    public var birthOffset: Float = 0
    public var birthOffsetVariance: Float = 0
    public var explosionWindSpeed: Float = 0
    public var textureCount = SIMD2<UInt32>(1, 1)
    /// Nil without flag 0x8000.
    public var frames: ParticleFrames?
    /// The source and destination blend members, 1 to 11; 0 is Zero.
    public var blend = SIMD2<UInt32>(5, 2)

    /// Nil when the shader sets the no-particle flag (0x08) or names no particle texture.
    public init?(shader: EffectShader) {
        let flags = shader.flags ?? 0
        guard
            flags & 0x08 == 0, let texture = shader.particleTexture, !texture.isEmpty
        else { return nil }
        self.texture = texture
        paletteTexture = shader.particlePaletteTexture.flatMap { $0.isEmpty ? nil : $0 }
        paletteColor = flags & 0x10000 != 0
        paletteAlpha = flags & 0x20000 != 0
        let value = { (member: EffectShaderMember) in Self.float(shader, member) }
        birth.rampUp = max(value(.particleBirthRampUpTime) ?? 0, 0)
        birth.full = max(value(.particleFullBirthTime) ?? 0, 0)
        birth.rampDown = max(value(.particleBirthRampDownTime) ?? 0, 0)
        birth.fullCount = max(value(.particleFullBirthRatio) ?? 0, 0)
        birth.persistentCount = max(value(.particlePersistentCount) ?? 0, 0)
        lifetime = max(value(.particleLifetime) ?? 1, 0.001)
        lifetimeVariance = max(value(.particleLifetimeVariance) ?? 0, 0)
        speedAlongNormal = value(.particleInitialSpeedAlongNormal) ?? 0
        accelerationAlongNormal = value(.particleAccelerationAlongNormal) ?? 0
        speedVariance = max(value(.particleInitialSpeedVariance) ?? 0, 0)
        initialVelocity = SIMD3(
            value(.particleInitialVelocity1) ?? 0, value(.particleInitialVelocity2) ?? 0,
            value(.particleInitialVelocity3) ?? 0
        )
        acceleration = SIMD3(
            value(.particleAcceleration1) ?? 0, value(.particleAcceleration2) ?? 0,
            value(.particleAcceleration3) ?? 0
        )
        rotation = value(.particleInitialRotation) ?? 0
        rotationVariance = value(.particleInitialRotationVariance) ?? 0
        rotationSpeed = value(.particleRotationSpeed) ?? 0
        rotationSpeedVariance = value(.particleRotationSpeedVariance) ?? 0
        scaleKey1 = SIMD2(value(.particleScaleKey1) ?? 1, value(.particleScaleKey1Time) ?? 0)
        scaleKey2 = SIMD2(value(.particleScaleKey2) ?? 1, value(.particleScaleKey2Time) ?? 1)
        colorKeys = Self.colorKeys(shader)
        colorScale = value(.colorScale) ?? 1
        birthOffset = value(.birthPositionOffset) ?? 0
        birthOffsetVariance = value(.birthPositionOffsetVariance) ?? 0
        explosionWindSpeed = value(.explosionWindSpeed) ?? 0
        textureCount = SIMD2(
            max(Self.word(shader, .textureCountU) ?? 1, 1),
            max(Self.word(shader, .textureCountV) ?? 1, 1)
        )
        if flags & 0x8000 != 0 {
            frames = Self.frames(shader)
        }
        blend = SIMD2(
            Self.word(shader, .particleSourceBlend) ?? 5, Self.word(shader, .particleDestBlend) ?? 2
        )
    }

    /// Emitter blocks for one target: enough for the larger of the full and persistent counts.
    public var emitterCount: Int {
        let most = max(birth.fullCount, birth.persistentCount)
        guard most.isFinite, most > 0 else { return 0 }
        return Int((most / Float(Self.emitterSize)).rounded(.up))
    }

    /// The live particle target at `age` seconds, times the global `density`, capped by the
    /// emitter blocks.
    public func target(at age: Float, density: Float) -> Float {
        let count = birth.count(at: age) * max(density, 0)
        return min(count, Float(emitterCount * Self.emitterSize))
    }

    /// Size over the life share `s`: 0 up to key 1, on to key 2, then down to 0 at the end.
    public func size(at share: Float) -> Float {
        let (first, second) = (scaleKey1, scaleKey2)
        let share = min(max(share, 0), 1)
        if share <= first.y {
            return first.y > 0 ? first.x * share / first.y : first.x
        }
        if share <= second.y {
            let span = second.y - first.y
            return span > 0 ? first.x + (second.x - first.x) * (share - first.y) / span : second.x
        }
        let rest = 1 - second.y
        return rest > 0 ? second.x * (1 - share) / rest : 0
    }

    /// Colour and alpha over the life share `s`: key 1 rises from alpha 0, blends through the
    /// keys, then key 3 fades to alpha 0 at the end.
    public func color(at share: Float) -> SIMD4<Float> {
        guard let first = colorKeys.first, let last = colorKeys.last else {
            return SIMD4(1, 1, 1, 1)
        }
        let share = min(max(share, 0), 1)
        if share <= first.time {
            let rise = first.time > 0 ? share / first.time : 1
            return SIMD4(first.color, first.alpha * rise)
        }
        var previous = first
        for key in colorKeys.dropFirst() {
            if share <= key.time {
                let span = key.time - previous.time
                let mix = span > 0 ? (share - previous.time) / span : 1
                return SIMD4(
                    previous.color + (key.color - previous.color) * mix,
                    previous.alpha + (key.alpha - previous.alpha) * mix
                )
            }
            previous = key
        }
        let rest = 1 - last.time
        let fade = rest > 0 ? (1 - share) / rest : 0
        return SIMD4(last.color, last.alpha * fade)
    }

    private static func colorKeys(_ shader: EffectShader) -> [ParticleColorKey] {
        let members: [[EffectShaderMember]] = [
            [.colorKey1, .colorKey1Alpha, .colorKey1Time],
            [.colorKey2, .colorKey2Alpha, .colorKey2Time],
            [.colorKey3, .colorKey3Alpha, .colorKey3Time]
        ]
        var keys: [ParticleColorKey] = []
        for member in members {
            let (color, alpha, time) = (member[0], member[1], member[2])
            guard case let .color(bytes) = shader.value(color) else { break }
            let srgb = SIMD3<Float>(Float(bytes.x), Float(bytes.y), Float(bytes.z)) / 255
            keys.append(ParticleColorKey(
                color: SIMD3(pow(srgb.x, 2.2), pow(srgb.y, 2.2), pow(srgb.z, 2.2)),
                alpha: min(max(float(shader, alpha) ?? 1, 0), 1),
                time: max(min(float(shader, time) ?? 0, 1), keys.last?.time ?? 0)
            ))
        }
        return keys
    }

    private static func frames(_ shader: EffectShader) -> ParticleFrames {
        let word = { (member: EffectShaderMember) in Float(Self.word(shader, member) ?? 0) }
        return ParticleFrames(
            start: word(.animatedStartFrame), startVariation: word(.animatedStartFrameVariation),
            end: word(.animatedEndFrame), loopStart: word(.animatedLoopStartFrame),
            loopStartVariation: word(.animatedLoopStartVariation),
            count: word(.animatedFrameCount), countVariation: word(.animatedFrameCountVariation)
        )
    }

    private static func float(_ shader: EffectShader, _ member: EffectShaderMember) -> Float? {
        guard case let .float(value) = shader.value(member), value.isFinite else { return nil }
        return value
    }

    private static func word(_ shader: EffectShader, _ member: EffectShaderMember) -> UInt32? {
        guard case let .uint(value) = shader.value(member) else { return nil }
        return value
    }
}
