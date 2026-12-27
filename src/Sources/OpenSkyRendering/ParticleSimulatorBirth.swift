// Particle birth: where and how a new particle starts. Modifier semantics and what OpenSky infers:
// docs/skyrim/formats/nif-particles.md#parameter-modifiers.

import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import OpenSkyRenderCore
import simd

nonisolated extension ParticleSimulator {
    mutating func makeParticle(emitter: ParticleEmitter) -> SimulatedParticle {
        let modelTransform = placementTransform * definition.worldTransform
        let scale = modelTransform.particleScale
        let birth = sampleBirth(emitter)
        let worldPosition4 = modelTransform * SIMD4(birth.position, 1)
        let declination = emitter.declination + random.signed() * emitter.declinationVariation
        let planar = emitter.planarAngle + random.signed() * emitter.planarAngleVariation
        let localDirection = birth.direction ?? emitter.objectTransform.turned(SIMD3(
            sin(declination) * cos(planar),
            sin(declination) * sin(planar),
            cos(declination)
        ))
        let worldVelocity4 = modelTransform * SIMD4(localDirection, 0)
        let transformedDirection = SIMD3(
            worldVelocity4.x, worldVelocity4.y, worldVelocity4.z
        )
        let directionLength = simd_length(transformedDirection)
        let direction = directionLength > .ulpOfOne
            ? transformedDirection / directionLength : SIMD3<Float>(0, 0, 1)
        // The variation of the speed and the life span counts half to each side.
        let speed = emitter.speed + random.signed() * emitter.speedVariation / 2
        let lifetime = max(emitter.lifeSpan + random.signed() * emitter.lifeSpanVariation / 2, 0.01)
        let radius = max(emitter.initialRadius + random.signed() * emitter.radiusVariation, 0.01)
            * distanceScale.size * scale
        let atlasCount = max(definition.subtextureOffsets.count, 1)
        var particle = SimulatedParticle(
            position: SIMD3(worldPosition4.x, worldPosition4.y, worldPosition4.z),
            velocity: direction * (speed * scale),
            initialColor: emitter.initialColor,
            color: colourRamp?.colour(at: 0) ?? emitter.initialColor,
            initialRadius: radius,
            radius: radius,
            age: 0,
            lifetime: lifetime,
            atlasIndex: min(Int(random.unit() * Float(atlasCount)), atlasCount - 1)
        )
        applyBirthModifiers(to: &particle)
        return particle
    }

    /// Birth position in system space, and a start direction when the shape sets one.
    private mutating func sampleBirth(
        _ emitter: ParticleEmitter
    ) -> (position: SIMD3<Float>, direction: SIMD3<Float>?) {
        if case let .array(source) = emitter.shape {
            return (arrayPosition(source), nil)
        }
        guard case let .mesh(source) = emitter.shape else {
            let place = emitter.objectTransform * SIMD4(samplePosition(shape: emitter.shape), 1)
            return (SIMD3(place.x, place.y, place.z), nil)
        }
        let sampler = MeshEmitterSampler(source: source)
        let point = sampler.sample { random.unit() }
        let direction: SIMD3<Float>? = switch source.velocity {
        case .normals: point.normal
        case .direction: source.emissionAxis
        case .random: randomDirection()
        }
        return (point.position, direction)
    }

    /// A point on a random source line, own and target sources equally likely, in system
    /// space. With no source the particle starts at the system's origin.
    private mutating func arrayPosition(_ source: ParticleArraySource) -> SIMD3<Float> {
        let count = source.segments.count + arrayTargets.count
        guard count > 0 else { return .zero }
        let pick = min(Int(random.unit() * Float(count)), count - 1)
        let along = random.unit()
        guard pick >= source.segments.count else {
            return source.segments[pick].point(at: along)
        }
        let world = arrayTargets[pick - source.segments.count].point(at: along)
        let local = (placementTransform * definition.worldTransform).inverse * SIMD4(world, 1)
        return SIMD3(local.x, local.y, local.z)
    }

    private mutating func randomDirection() -> SIMD3<Float> {
        let z = random.signed()
        let angle = random.unit() * 2 * Float.pi
        let xy = sqrt(max(1 - z * z, 0))
        return SIMD3(xy * cos(angle), xy * sin(angle), z)
    }

    private mutating func samplePosition(shape: ParticleEmitter.Shape) -> SIMD3<Float> {
        switch shape {
        case let .box(width, height, depth):
            return SIMD3(random.signed() * width, random.signed() * height, random.signed() * depth)
                * 0.5
        case let .cylinder(radius, height):
            let angle = random.unit() * 2 * Float.pi
            let distance = random.unit() * radius
            return SIMD3(
                cos(angle) * distance,
                sin(angle) * distance,
                random.signed() * height * 0.5
            )
        case let .sphere(radius):
            // Two even angles, so more start near the middle and the poles.
            let tilt = random.unit() * 2 * Float.pi
            let turn = random.unit() * 2 * Float.pi
            return SIMD3(sin(tilt) * cos(turn), sin(tilt) * sin(turn), cos(tilt))
                * (random.unit() * radius)
        case .mesh, .array:
            return .zero
        }
    }

    /// Sets the start values the rotation, sub-texture, and inherit velocity modifiers give.
    private mutating func applyBirthModifiers(to particle: inout SimulatedParticle) {
        for modifier in activeModifiers {
            switch modifier.kind {
            case let .rotation(rotation):
                particle.rotation = rotation.angle + random.signed() * rotation.angleVariation
                let speed = rotation.speed + random.signed() * rotation.speedVariation
                let flips = rotation.randomSpeedSign && random.unit() < 0.5
                particle.rotationSpeed = flips ? -speed : speed
                if rotation.randomAxis {
                    particle.axis = randomDirection()
                } else if simd_length_squared(rotation.axis) > 1e-8 {
                    particle.axis = simd_normalize(rotation.axis)
                }
            case let .subTex(subTexture):
                particle.frames = SIMD3(
                    subTexture.startFrame + random.unit() * subTexture.startFrameFudge,
                    subTexture.loopStartFrame + random.unit() * subTexture.loopStartFrameFudge,
                    subTexture.frameCount + random.unit() * subTexture.frameCountFudge
                )
                particle.atlasIndex = subTexture.frame(
                    at: 0, drawn: particle.frames,
                    frameTotal: definition.subtextureOffsets.count
                )
            case let .inheritVelocity(inherit):
                // A local-space system already carries its particles along.
                guard definition.worldSpace, random.unit() * 100 < inherit.chance else { continue }
                let low = max(inherit.multiplier * (1 - inherit.variation), 0)
                let high = inherit.multiplier * (1 + inherit.variation)
                let share = low + random.unit() * (high - low)
                particle.velocity += inheritVelocity * share
            default:
                break
            }
        }
    }
}

/// Deterministic generator: stable frames/tests across processes and machines.
nonisolated struct ParticleRandom {
    private var generator: SplitMix64

    init(seed: UInt64) {
        generator = SplitMix64(seed: seed == 0 ? SplitMix64.increment : seed)
    }

    /// Uses the low 24 bits, unlike `SplitMix64.unitFloat()`, to keep existing streams.
    mutating func unit() -> Float {
        Float(generator.next() & 0x00FF_FFFF) / Float(0x0100_0000)
    }

    mutating func signed() -> Float {
        unit() * 2 - 1
    }
}
