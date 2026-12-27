// The modifiers that push, slow, stop, or wrap a particle as it moves: bombs,
// gravity, drag, and colliders placed in the world for one step, and recycle
// bounds kept in the system's own space. Semantics: docs/skyrim/formats/nif-particles.md.

import OpenSkyFormatsMesh
import simd

nonisolated struct ParticleForceField {
    private var bombs: [ParticleBomb] = []
    private var gravities: [ParticleGravity] = []
    private var drags: [ParticleDrag] = []
    private var colliders: [ParticleCollider] = []
    private var recycleBounds: [ParticleRecycleBound] = []
    private let toSystem: float4x4
    private let toWorld: float4x4

    /// `modifiers` are the active ones; `modelTransform` takes system space to the world. Its
    /// scale also counts for a world-space system. `movement` gives what the named nodes moved
    /// by since the rest pose, in system space.
    init(
        modifiers: [ParticleModifier], modelTransform: float4x4, worldSpace: Bool = true,
        movement: ([String]) -> float4x4 = { _ in matrix_identity_float4x4 }
    ) {
        let scale = modelTransform.particleScale
        toWorld = modelTransform
        toSystem = modelTransform.inverse
        for modifier in modifiers {
            let toPlace = modelTransform * movement(modifier.objectNodes)
            switch modifier.kind {
            case let .bomb(bomb):
                bombs.append(bomb.transformed(by: toPlace).scaled(by: scale))
            case var .gravity(gravity):
                gravity.worldAligned = gravity.worldAligned && worldSpace
                gravities.append(gravity.transformed(by: toPlace).scaled(by: scale))
            case let .drag(drag):
                drags.append(drag.transformed(by: toPlace).scaled(by: scale))
            case let .colliders(list):
                colliders += list.map {
                    $0.transformed(by: modelTransform * movement($0.objectNodes))
                }
            case let .recycleBound(bound): recycleBounds.append(bound)
            default: break
            }
        }
    }

    /// Steps `particle` by its velocity. False when a collider kills it.
    func move(
        _ particle: inout SimulatedParticle,
        deltaTime: Float,
        random: inout ParticleRandom
    ) -> Bool {
        for bomb in bombs {
            particle.velocity += bomb.acceleration(at: particle.position) * deltaTime
        }
        for gravity in gravities {
            particle.velocity += gravity.acceleration(at: particle.position) * deltaTime
            guard gravity.turbulencePush > 0 else { continue }
            let push = SIMD3(random.signed(), random.signed(), random.signed())
            particle.velocity += push * gravity.turbulencePush * deltaTime
        }
        for drag in drags {
            particle.velocity = drag.slowed(
                particle.velocity, at: particle.position, deltaTime: deltaTime
            )
        }
        let start = particle.position
        var end = start + particle.velocity * deltaTime
        // The earliest hit wins, and a particle bounces once in a step.
        let hits = colliders.compactMap { collider in
            collider.contact(from: start, to: end).map { (collider, $0) }
        }
        if let (collider, contact) = hits.min(by: { $0.1.time < $1.1.time }) {
            guard !collider.diesOnCollide else { return false }
            particle.velocity = collider.bounced(particle.velocity, off: contact.normal)
            end = contact.position + particle.velocity * (deltaTime * (1 - contact.time))
        }
        particle.position = recycleBounds.isEmpty ? end : wrapped(end)
        return true
    }

    private func wrapped(_ point: SIMD3<Float>) -> SIMD3<Float> {
        let local4 = toSystem * SIMD4(point, 1)
        var local = SIMD3(local4.x, local4.y, local4.z)
        for bound in recycleBounds {
            local = bound.wrapped(local)
        }
        let world = toWorld * SIMD4(local, 1)
        return SIMD3(world.x, world.y, world.z)
    }
}

nonisolated extension float4x4 {
    /// The size a system placed by this transform draws and moves its particles at.
    var particleScale: Float {
        simd_length(SIMD3(columns.0.x, columns.0.y, columns.0.z))
    }

    /// `direction` turned by this transform, unit length; not moved or scaled.
    func turned(_ direction: SIMD3<Float>) -> SIMD3<Float> {
        let turned = self * SIMD4(direction, 0)
        let length = simd_length(turned)
        return length > .ulpOfOne ? SIMD3(turned.x, turned.y, turned.z) / length : direction
    }
}
