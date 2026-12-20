// Effect shader particles: each effect's live particles drawn as one billboard batch with the
// effect's texture, palette, and blend
// (docs/skyrim/formats/effect-shaders.md#how-the-game-emits-particles).

@preconcurrency @unsafe public import Metal
import OpenSkyFormatsCore
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

/// The batches of one frame and the buffers they are written to.
struct ShaderParticleBatches {
    struct Batch {
        let instances: [ParticleGPUInstance]
        let texture: any MTLTexture
        let effect: RenderEffectMaterial
        let blend: ParticleBlendMode
    }

    var batches: [Batch] = []
    var instanceBuffer: (any MTLBuffer)?
    var uniformBuffer: (any MTLBuffer)?
    var instanceCapacity = 0
    var batchCapacity = 0
    /// Particles the last frame drew, for the readout.
    var lastDrawn = 0
}

nonisolated extension ParticleBlendMode {
    /// The `EFSH` blend members, 1 Zero to 11 SrcAlphaSat, as the particle pipelines take them.
    init(effectShaderSource source: UInt32, destination: UInt32) {
        switch (source, destination) {
        case (5, 2): self = .additive
        case (2, 2): self = .additiveOne
        case (9, 1): self = .multiply
        default: self = .alpha
        }
    }
}

extension Renderer {
    /// Replaces the effect shader particles. `textures` holds the particle and palette
    /// textures by their `textures\` path; a texture that did not load draws white.
    public func setShaderParticles(
        _ draws: [EffectShaderParticleDraw], textures: [String: any MTLTexture]
    ) {
        let white = swf.whiteTexture
        effects.shaderParticles.batches = draws.map { draw in
            let look = draw.look
            let palette = look.paletteTexture.flatMap { textures[$0] }
            let shading = EffectShading(
                baseColor: SIMD4(repeating: 1),
                baseColorScale: EffectShaderParticleLook.colorScaleFactor * look.colorScale,
                paletteTexture: look.paletteTexture, paletteColor: look.paletteColor,
                paletteAlpha: look.paletteAlpha, falloff: nil, vertexColors: true,
                vertexAlpha: true
            )
            let count = SIMD2<Float>(
                Float(max(look.textureCount.x, 1)), Float(max(look.textureCount.y, 1))
            )
            return ShaderParticleBatches.Batch(
                instances: draw.particles.map { particle in
                    let cell = SIMD2<Float>(Float(particle.cell.x), Float(particle.cell.y))
                    return ParticleGPUInstance(
                        positionSize: SIMD4(particle.position, particle.halfSize),
                        color: particle.color,
                        uvRect: SIMD4(lowHalf: cell / count, highHalf: 1 / count),
                        rotation: SIMD4(cos(particle.rotation), sin(particle.rotation), 0, 0)
                    )
                },
                texture: textures[look.texture] ?? white,
                effect: RenderEffectMaterial(shading: shading, palette: palette),
                blend: ParticleBlendMode(
                    effectShaderSource: look.blend.x, destination: look.blend.y
                )
            )
        }
        growShaderParticleBuffers()
    }

    private func growShaderParticleBuffers() {
        let layer = effects.shaderParticles
        let instances = layer.batches.reduce(0) { $0 + $1.instances.count }
        let frames = GPUFactory.maxFramesInFlight
        var retiring: [any MTLAllocation] = []
        var added: [any MTLAllocation] = []
        if instances > layer.instanceCapacity {
            let capacity = max(instances, layer.instanceCapacity * 2, 256)
            if
                let buffer = device.makeBuffer(
                    length: capacity * frames * MemoryLayout<ParticleGPUInstance>.stride,
                    options: .storageModeShared
                )
            {
                buffer.label = "Effect shader particles"
                layer.instanceBuffer.map { retiring.append($0) }
                added.append(buffer)
                effects.shaderParticles.instanceBuffer = buffer
                effects.shaderParticles.instanceCapacity = capacity
            }
        }
        if layer.batches.count > layer.batchCapacity {
            let capacity = max(layer.batches.count, layer.batchCapacity * 2, 8)
            if
                let buffer = device.makeBuffer(
                    length: capacity * frames * ParticlePlayback.effectStride,
                    options: .storageModeShared
                )
            {
                buffer.label = "Effect shader particle uniforms"
                layer.uniformBuffer.map { retiring.append($0) }
                added.append(buffer)
                effects.shaderParticles.uniformBuffer = buffer
                effects.shaderParticles.batchCapacity = capacity
            }
        }
        if !added.isEmpty {
            residencySet.addAllocations(added)
            residencySet.commit()
        }
        retireAllocations(retiring)
    }

    /// Draws each batch as one instanced billboard call, depth tested and writing no depth.
    func encodeShaderParticles(state: inout ScenePassState) {
        effects.shaderParticles.lastDrawn = 0
        let layer = effects.shaderParticles
        guard
            particlesEnabled, !layer.batches.isEmpty, let instanceBuffer = layer.instanceBuffer,
            let uniformBuffer = layer.uniformBuffer
        else { return }
        state.encoder.setDepthStencilState(waterDepthState)
        state.encoder.setStencilReferenceValue(MaterialDepthStates.stencilReference)
        state.encoder.setTriangleFillMode(.fill)
        defer { state.encoder.setTriangleFillMode(state.fillMode) }
        let stride = MemoryLayout<ParticleGPUInstance>.stride
        var cursor = state.slot * layer.instanceCapacity
        for (index, batch) in layer.batches.enumerated()
            where index < layer.batchCapacity && !batch.instances.isEmpty
        {
            let count = min(
                batch.instances.count,
                layer.instanceCapacity * (state.slot + 1) - cursor
            )
            guard count > 0 else { break }
            batch.instances.withUnsafeBytes { bytes in
                guard let base = bytes.baseAddress else { return }
                unsafe instanceBuffer.contents().advanced(by: cursor * stride)
                    .copyMemory(from: base, byteCount: count * stride)
            }
            var uniforms = ParticleEffectUniforms(
                flags: batch.effect.flags, pointLightCount: 0,
                baseColorScale: batch.effect.baseColorScale, softDepth: batch.effect.softDepth,
                baseColor: batch.effect.baseColor, falloff: batch.effect.falloff,
                lighting: SIMD4(0, batch.blend.addsLight ? 1 : 0, 0, 0), emittance: .zero
            )
            let uniformOffset = (state.slot * layer.batchCapacity + index)
                * ParticlePlayback.effectStride
            unsafe uniformBuffer.contents().advanced(by: uniformOffset).copyMemory(
                from: &uniforms, byteCount: MemoryLayout<ParticleEffectUniforms>.size
            )
            state.encoder.setRenderPipelineState(particlePipelines.pipeline(for: batch.blend))
            argumentTable.setAddress(
                instanceBuffer.gpuAddress + UInt64(cursor * stride),
                index: BufferIndex.particleInstances.rawValue
            )
            argumentTable.setTexture(
                streamedBinding(batch.texture), index: TextureIndex.diffuse.rawValue
            )
            bind(ReactiveParticleDraw.Effect(
                uniforms: uniformBuffer.gpuAddress + UInt64(uniformOffset),
                lights: pointLightBuffer.gpuAddress,
                palette: streamedBinding(batch.effect.palette ?? batch.texture)
            ))
            state.encoder.setCullMode(.none)
            state.encoder.drawPrimitives(
                primitiveType: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: count
            )
            cursor += count
            state.stats.drawCalls += 1
            state.stats.drawnInstances += count
            effects.shaderParticles.lastDrawn += count
        }
    }
}
