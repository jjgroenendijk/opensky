// One step of the living particles: they age, turn, move, and die. Modifier semantics:
// docs/skyrim/formats/nif-particles.md.

import OpenSkyFormatsMesh
import OpenSkyRenderCore
import simd

nonisolated extension ParticleSimulator {
    mutating func updateExisting(deltaTime: Float, wind: WindState) {
        let model = placementTransform * definition.worldTransform
        let push = push(of: wind, model: model)
        let field = ParticleForceField(
            modifiers: activeModifiers, modelTransform: model, worldSpace: definition.worldSpace,
            movement: movement(of:)
        )
        // A local array: an element of `particles` passed inout to a method of `self`
        // made Swift copy the whole simulator and its particles for each particle.
        var live = particles
        particles = []
        var dead = RangeSet<Int>()
        for index in live.indices.reversed() {
            // A new particle moves only for the part of the step it lived.
            let deltaTime = live[index].firstStep ?? deltaTime
            live[index].firstStep = nil
            live[index].age += deltaTime
            if live[index].trail?.isCut == true || live[index].age >= live[index].lifetime {
                if !shrinkTrail(of: &live[index], deltaTime: deltaTime) {
                    dead.insert(index, within: live)
                }
                continue
            }
            live[index].rotation = ParticleSpin.advanced(
                live[index].rotation, by: live[index].rotationSpeed * deltaTime
            )
            for modifier in activeModifiers {
                apply(modifier, to: &live[index], wind: push * deltaTime)
            }
            if field.move(&live[index], deltaTime: deltaTime, random: &random) {
                live[index].extendTrail(deltaTime: deltaTime, life: trailLife)
            } else if !shrinkTrail(of: &live[index], deltaTime: deltaTime) {
                dead.insert(index, within: live)
            }
        }
        live.removeSubranges(dead)
        particles = live
    }

    /// The push per second of a wind modifier with a strength of 1. The wind is in the
    /// system's own space (docs/skyrim/rendering/particle-motion.md#wind).
    private func push(of wind: WindState, model: float4x4) -> SIMD3<Float> {
        let flat = SIMD3(wind.particleDirection, 0)
        let direction = definition.worldSpace ? flat : model.turned(flat)
        return direction * (100 * wind.speed * model.particleScale)
    }

    /// Applies a modifier that changes a live particle by its age. `wind` is this step's push.
    private func apply(
        _ modifier: ParticleModifier,
        to particle: inout SimulatedParticle,
        wind: SIMD3<Float>
    ) {
        let fraction = particle.age / particle.lifetime
        switch modifier.kind {
        case let .wind(strength):
            particle.velocity += wind * strength
        case let .simpleColour(ramp):
            particle.color = ramp.colour(at: fraction)
        case let .scale(scales):
            particle.radius = scaledRadius(
                initial: particle.initialRadius, scales: scales, fraction: fraction
            )
        case let .subTex(subTexture):
            particle.atlasIndex = subTexture.frame(
                at: fraction, drawn: particle.frames,
                frameTotal: definition.subtextureOffsets.count
            )
        default:
            break
        }
    }

    /// Seconds a trail point lives.
    private var trailLife: Float {
        ParticleTrail.life(pointCount: definition.trailPointCount)
    }

    /// A dead particle stays until its trail is gone. False when nothing is left of it.
    private func shrinkTrail(of particle: inout SimulatedParticle, deltaTime: Float) -> Bool {
        particle.trail?.shrink(deltaTime: deltaTime, life: trailLife)
        return particle.trail?.points.isEmpty == false
    }

    /// Gives each new particle of a strip system the first point of its trail.
    mutating func startTrails() {
        guard definition.isStrip else { return }
        for index in particles.indices where particles[index].trail == nil {
            particles[index].trail = ParticleTrail(
                start: ParticleTrail.Point(of: particles[index]),
                limit: ParticleTrail.pointLimit(pointCount: definition.trailPointCount)
            )
        }
    }

    private func scaledRadius(initial: Float, scales: [Float], fraction: Float) -> Float {
        guard let first = scales.first else { return initial }
        guard scales.count > 1 else { return max(initial * first, 0.01) }
        let position = simd_clamp(fraction, 0, 1) * Float(scales.count - 1)
        let lower = min(Int(position), scales.count - 1)
        let upper = min(lower + 1, scales.count - 1)
        let scale = scales[lower] * (1 - position.truncatingRemainder(dividingBy: 1))
            + scales[upper] * position.truncatingRemainder(dividingBy: 1)
        return max(initial * scale, 0.01)
    }
}
