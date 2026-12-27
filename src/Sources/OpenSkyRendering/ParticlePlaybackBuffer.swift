// Fills a particle system's slot of its instance buffer each frame: square billboards,
// or ribbon bands for trails and lightning (docs/skyrim/rendering/particles.md).

import Metal
import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import OpenSkyRenderCore
import simd

/// Layout mirrored by ParticleInstance in ShaderTypes.h.
nonisolated public struct ParticleGPUInstance: Sendable {
    let positionSize: SIMD4<Float>
    let color: SIMD4<Float>
    let uvRect: SIMD4<Float>
    /// The cosine and sine of the billboard turn in x and y; a ribbon's end point and width,
    /// or the side of a trail's ribbon.
    let rotation: SIMD4<Float>
}

nonisolated extension ParticlePlayback {
    /// Writes the live particles into the slot's range. `viewer` fades the squares by their
    /// distance; `sorted` draws a blend that depends on order far to near.
    func prepareBuffer(
        slot: Int, viewer: SIMD3<Float>? = nil, sorted: Bool = false
    ) -> (offset: Int, count: Int) {
        let simulator = simulator
        let offset = slot * instanceCapacity * MemoryLayout<ParticleGPUInstance>.stride
        guard simulator.isVisible, meshModel == nil else { return (offset, 0) }
        let instances = Array(
            instances(simulator, viewer: viewer, sorted: sorted).prefix(instanceCapacity)
        )
        guard !instances.isEmpty else { return (offset, 0) }
        instances.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            unsafe instanceBuffer.contents().advanced(by: offset).copyMemory(
                from: base,
                byteCount: bytes.count
            )
        }
        return (offset, instances.count)
    }

    private func instances(
        _ simulator: ParticleSimulator, viewer: SIMD3<Float>?, sorted: Bool
    ) -> [ParticleGPUInstance] {
        if lightning != nil {
            let model = simulator.placementTransform * simulator.definition.worldTransform
            return lightningQuads.map { $0.instance(model: model) }
        }
        if simulator.definition.isStrip {
            return simulator.particles.flatMap { $0.trail?.instances ?? [] }
        }
        let definition = simulator.definition
        var particles = simulator.particles.compactMap { Self.seen($0, definition, viewer) }
        guard !particles.isEmpty else { return [] }
        if sorted, let viewer, blendMode.dependsOnOrder {
            particles = ParticleDrawOrder.backToFront(particles, viewer: viewer, at: \.position)
        }
        let offsets = simulator.definition.subtextureOffsets
        return particles.map { particle in
            let uv = offsets.indices.contains(particle.atlasIndex)
                ? offsets[particle.atlasIndex] : SIMD4<Float>(0, 0, 1, 1)
            return ParticleGPUInstance(
                positionSize: SIMD4(particle.position, particle.radius),
                color: particle.color,
                uvRect: uv,
                rotation: definition.hasRotationAngles
                    ? SIMD4(cos(particle.rotation), sin(particle.rotation), 0, 0)
                    : SIMD4(1, 0, 0, 0)
            )
        }
    }

    /// The particle with the fade of its distance to the viewer; nil for one not drawn.
    static func seen(
        _ particle: SimulatedParticle, _ definition: ParticleSystemDefinition,
        _ viewer: SIMD3<Float>?
    ) -> SimulatedParticle? {
        var faded = particle
        if let viewer {
            faded.color.w *= definition.cameraAlpha(at: simd_distance(particle.position, viewer))
        }
        let least = definition.hasRotationAngles ? ParticleSystemDefinition.leastTurnedAlpha : 0
        return faded.color.w > least ? faded : nil
    }

    private static func point(_ matrix: float4x4, _ point: SIMD3<Float>) -> SIMD3<Float> {
        let moved = matrix * SIMD4(point, 1)
        return SIMD3(moved.x, moved.y, moved.z)
    }

    /// Whether the view can hold a live particle, or the bolt. The bound in the file is not
    /// used, as in the game.
    func isInside(_ frustum: Frustum) -> Bool {
        if let lightning {
            return frustum.intersects(lightningBounds(lightning.parameters))
        }
        return simulator.bound.sphere.map {
            frustum.intersects(centre: $0.centre, radius: $0.radius)
        } ?? false
    }

    /// The reach of a bolt: its length along +Y, widened by its bend and width.
    private func lightningBounds(_ bolt: ParticleLightning) -> ModelBounds {
        let simulator = simulator
        let model = simulator.placementTransform * simulator.definition.worldTransform
        let side = abs(bolt.arcOffset) + bolt.width
        let reach = bolt.length + abs(bolt.lengthVariation)
        var lower = SIMD3<Float>(repeating: .greatestFiniteMagnitude)
        var upper = -lower
        for corner in [
            SIMD3<Float>(-side, 0, -side),
            SIMD3(side, reach, side),
            SIMD3(-side, reach, side),
            SIMD3(side, 0, -side)
        ] {
            let point = Self.point(model, corner)
            lower = simd_min(lower, point)
            upper = simd_max(upper, point)
        }
        return ModelBounds(min: lower, max: upper)
    }
}
