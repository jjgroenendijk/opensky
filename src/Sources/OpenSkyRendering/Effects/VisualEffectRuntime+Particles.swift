// The effect shader particles of the live effects: one emitter per effect, stepped with the
// global particle density (docs/skyrim/formats/effect-shaders.md#how-the-game-emits-particles).

public import OpenSkyFormatsCore
public import simd

/// One effect's live particles, as the renderer draws them.
nonisolated public struct EffectShaderParticleDraw: Equatable, Sendable {
    public let look: EffectShaderParticleLook
    public let particles: [EffectShaderParticle]
}

nonisolated extension VisualEffectRuntime {
    /// The particle budget setting: above it the density falls as its square.
    public static let particleBudget: Float = 750

    /// The global density for `liveCount` particles: 1 at or below the budget, else
    /// `(budget / count)^2`, so 1000 live particles give 0.5625.
    public static func particleDensity(liveCount: Int, budget: Float = particleBudget) -> Float {
        let count = Float(liveCount)
        guard count > budget, count > 0 else { return 1 }
        let share = budget / count
        return share * share
    }

    /// Particles alive in every effect.
    public var liveParticleCount: Int {
        particleEmitters.values.reduce(0) { $0 + $1.liveCount }
    }

    /// Ages and births every effect's particles. `sampler` gives the birth points of an
    /// anchor; an anchor without one births nothing this step. `otherLiveParticles` are the
    /// live particles of the one other system the game counts toward the budget.
    public mutating func advanceParticles(
        _ seconds: Float,
        otherLiveParticles: Int = 0,
        sampler: (EffectAnchor) -> ((inout SplitMix64) -> ParticleEmissionPoint?)?
    ) {
        let live = Set(instances.map(\.id))
        particleEmitters = particleEmitters.filter { live.contains($0.key) }
        let density = Self.particleDensity(liveCount: liveParticleCount + otherLiveParticles)
        for instance in instances {
            guard var emitter = particleEmitters[instance.id] else { continue }
            let sample = sampler(instance.anchor)
            emitter.advance(seconds: seconds, effectAge: instance.elapsed, density: density) {
                sample?(&$0)
            }
            particleEmitters[instance.id] = emitter
        }
    }

    /// The live particles of each effect; `windPoint` gives an anchor's emitter origin.
    public func particleDraws(
        windPoint: (EffectAnchor) -> SIMD3<Float>?
    ) -> [EffectShaderParticleDraw] {
        instances.compactMap { instance in
            guard let emitter = particleEmitters[instance.id] else { return nil }
            let particles = emitter.particles(windPoint: windPoint(instance.anchor) ?? .zero)
            guard !particles.isEmpty else { return nil }
            return EffectShaderParticleDraw(look: emitter.look, particles: particles)
        }
    }
}

/// Birth points on a skeleton: a random point on a random bone segment, leaving at right
/// angles to the bone.
nonisolated public struct ParticleBoneSegments: Sendable {
    public let segments: [SIMD3<Float>]
    /// The named nodes a particle array walks; nil without bone names.
    public let nodes: ParticleArrayNodes?

    /// `matrices` in rig space, `parents` by bone index, `toWorld` the rig's placement.
    public init(
        matrices: [float4x4], parents: [Int], toWorld: float4x4, names: [String] = []
    ) {
        nodes = names.isEmpty ? nil : ParticleArrayNodes(
            names: names, parents: parents, matrices: matrices, toWorld: toWorld
        )
        var points: [SIMD3<Float>] = []
        for (index, parent) in parents.enumerated()
            where parent >= 0 && parent < matrices.count && index < matrices.count
        {
            let start = toWorld * matrices[parent].columns.3
            let end = toWorld * matrices[index].columns.3
            let from = SIMD3(start.x, start.y, start.z)
            let to = SIMD3(end.x, end.y, end.z)
            guard simd_distance_squared(from, to) > 1e-4 else { continue }
            points.append(from)
            points.append(to)
        }
        segments = points
    }

    public func sample(_ random: inout SplitMix64) -> ParticleEmissionPoint? {
        let count = segments.count / 2
        guard count > 0 else { return nil }
        let index = Int(random.next(upperBound: UInt64(count))) * 2
        let from = segments[index]
        let to = segments[index + 1]
        let along = to - from
        let point = from + along * random.unitFloat()
        let axis = simd_normalize(along)
        var direction = SIMD3(
            random.unitFloat() * 2 - 1, random.unitFloat() * 2 - 1, random.unitFloat() * 2 - 1
        )
        direction -= axis * simd_dot(direction, axis)
        if simd_length_squared(direction) < 1e-6 {
            direction = simd_cross(axis, abs(axis.z) < 0.9 ? SIMD3(0, 0, 1) : SIMD3(1, 0, 0))
        }
        return ParticleEmissionPoint(position: point, normal: simd_normalize(direction))
    }
}
