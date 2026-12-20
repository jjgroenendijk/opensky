// The particles one `EFSH` effect emits over its target: blocks of 78 slots, births from
// points on the target, and each particle's path, size, colour, and frame over its life
// (docs/skyrim/formats/effect-shaders.md#how-the-game-emits-particles). Pure values, no Metal.

public import OpenSkyFormatsCore
import simd

/// A point on the target a particle is born at, with the direction it leaves in.
nonisolated public struct ParticleEmissionPoint: Equatable, Sendable {
    public var position: SIMD3<Float>
    public var normal: SIMD3<Float>

    public init(position: SIMD3<Float>, normal: SIMD3<Float>) {
        self.position = position
        self.normal = normal
    }
}

/// One live particle as the renderer draws it.
nonisolated public struct EffectShaderParticle: Equatable, Sendable {
    public var position: SIMD3<Float>
    /// Half the width of the square, in game units.
    public var halfSize: Float
    public var color: SIMD4<Float>
    /// Radians the square is turned in screen space.
    public var rotation: Float
    /// Column and row of the texture cell.
    public var cell: SIMD2<UInt32>
}

nonisolated public struct EffectShaderParticleEmitter: Sendable {
    /// Half-size in game units per unit of particle scale: `1 / (tan(37.5°) × 1.3032254)`
    /// gives the clip-space size the game adds, about 0.767 (effect-shaders.md).
    public static let halfSizePerScale: Float = 0.767

    /// Values made once per slot and kept for every rebirth in it.
    struct Slot: Sendable {
        var lifeRate: Float
        var startAngle: Float
        var spin: Float
        var speedFactor: Float
        var cell: SIMD2<UInt32>
        var live: Live?
    }

    struct Live: Sendable {
        var birth: SIMD3<Float>
        var normal: SIMD3<Float>
        var age: Float = 0
        var frame: Float = 0
        var framesPerLife: Float = 0
    }

    public let look: EffectShaderParticleLook
    private var random: SplitMix64
    private var slots: [Slot] = []
    /// The share of a birth carried to the next step.
    private var carry: Float = 0

    public init(look: EffectShaderParticleLook, seed: UInt64) {
        self.look = look
        random = SplitMix64(seed: seed)
        let count = look.emitterCount * EffectShaderParticleLook.emitterSize
        slots = (0 ..< count).map { _ in Self.makeSlot(look, random: &random) }
    }

    public var liveCount: Int {
        slots.reduce(0) { $0 + ($1.live == nil ? 0 : 1) }
    }

    /// Ages every particle by `seconds`, then births toward the target at `effectAge`.
    /// `origin` is the wind point; `sample` picks a birth point on the target, nil when the
    /// target has none this frame.
    public mutating func advance(
        seconds: Float,
        effectAge: Float,
        density: Float,
        sample: (inout SplitMix64) -> ParticleEmissionPoint?
    ) {
        let step = seconds.isFinite ? max(seconds, 0) : 0
        for index in slots.indices {
            guard var live = slots[index].live else { continue }
            live.age += step
            if live.age * slots[index].lifeRate >= look.lifetime {
                slots[index].live = nil
                continue
            }
            if let frames = look.frames {
                live.frame += live.framesPerLife / look.lifetime * step
                if live.frame > frames.end {
                    live.frame = frames.loopStart
                        + random.unitFloat() * frames.loopStartVariation
                }
            }
            slots[index].live = live
        }
        let target = look.target(at: effectAge, density: density)
        carry += step / look.lifetime * target
        let open = min(Int(target.rounded(.up)), slots.count)
        var index = 0
        while carry >= 1, index < open {
            defer { index += 1 }
            guard slots[index].live == nil else { continue }
            guard let point = sample(&random) else { break }
            slots[index].live = born(at: point)
            carry -= 1
        }
        carry = min(carry, 1)
    }

    private mutating func born(at point: ParticleEmissionPoint) -> Live {
        let length = simd_length(point.normal)
        let normal = length > 1e-6 ? point.normal / length : SIMD3(0, 0, 1)
        let offset = look.birthOffset
            + (random.unitFloat() - 0.5) * look.birthOffsetVariance
        var live = Live(birth: point.position + normal * offset, normal: normal)
        if let frames = look.frames {
            live.framesPerLife = frames.count
                + random.unitFloat() * frames.countVariation
            live.frame = frames.start
                + random.unitFloat() * frames.startVariation
        }
        return live
    }

    /// The live particles; the wind blows from `windPoint`, in world space.
    public func particles(windPoint: SIMD3<Float>) -> [EffectShaderParticle] {
        slots.compactMap { slot in
            guard let live = slot.live else { return nil }
            let life = live.age * slot.lifeRate
            let share = min(life / look.lifetime, 1)
            let away = live.birth - windPoint
            let wind = simd_length_squared(away) > 1e-8 ? simd_normalize(away) : .zero
            let velocity = live.normal * look.speedAlongNormal * slot.speedFactor
                + look.initialVelocity + wind * look.explosionWindSpeed
            let push = live.normal * look.accelerationAlongNormal + look.acceleration
            let colour = look.color(at: share)
            return EffectShaderParticle(
                position: live.birth + life * velocity + 0.5 * life * life * push,
                halfSize: look.size(at: share) * Self.halfSizePerScale,
                color: colour,
                rotation: slot.startAngle + slot.spin * live.age,
                cell: look.frames == nil ? slot.cell : frameCell(live.frame)
            )
        }
    }

    private func frameCell(_ frame: Float) -> SIMD2<UInt32> {
        let whole = UInt32(max(frame.isFinite ? frame : 0, 0))
        let columns = max(look.textureCount.x, 1)
        return SIMD2(whole % columns, min(whole / columns, max(look.textureCount.y, 1) - 1))
    }

    private static func makeSlot(
        _ look: EffectShaderParticleLook,
        random: inout SplitMix64
    ) -> Slot {
        func spread(_ share: Float) -> Float {
            1 + (random.unitFloat() * 2 - 1) * share
        }
        func around(_ value: Float, _ variance: Float) -> Float {
            value + (random.unitFloat() * 2 - 1) * variance
        }
        let degrees = Float.pi / 180
        return Slot(
            lifeRate: max(spread(look.lifetimeVariance / look.lifetime), 0.01),
            startAngle: around(look.rotation, look.rotationVariance) * degrees,
            spin: around(look.rotationSpeed, look.rotationSpeedVariance) * degrees,
            speedFactor: look.speedAlongNormal == 0
                ? 1 : spread(look.speedVariance / abs(look.speedAlongNormal)),
            cell: SIMD2(
                UInt32(random.next(upperBound: UInt64(max(look.textureCount.x, 1)))),
                UInt32(random.next(upperBound: UInt64(max(look.textureCount.y, 1))))
            )
        )
    }
}
