// Water surfaces: cell planes and placed water meshes. Water renders after opaque and
// cutout geometry with read-only depth and a straight-alpha blend. To see how deep the
// water is, the scene encoder ends, its depth is copied, and a second encoder draws the
// water over the same targets (docs/skyrim/rendering/water.md). Soft effects read the same copy.

public import Metal
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

/// The scene depth copy the water and the soft effects read, and whether the split runs.
public struct WaterDepthState {
    /// Off draws the water in the scene encoder with a fixed middle depth.
    public var enabled = true
    var copy: any MTLTexture?
    /// Projection terms of this frame; nil when the projection is not a perspective one.
    var unproject: SIMD2<Float>?
    /// This frame's water reads the copy.
    var waterReads = false
    /// This frame copies the depth, for the water or for a soft effect in view.
    var copies = false
    /// `bScreenSpaceReflectionEnabled`: the water reflects the scene drawn before it.
    public var screenSpaceReflections = false
    var colorCopy: any MTLTexture?
    /// The scene colour after this frame's snow subsurface pass; nil when it did not run.
    var snowColour: (any MTLTexture)?
    /// This frame's water reflects the colour copy.
    var reflects = false
    /// This frame copies the colour, for the refraction and the reflection.
    var copiesColour = false
    /// The run-time cube map of water with no cube map file (RendererWaterCube.swift).
    var cube: WaterCubeCapture?

    public init() {}

    /// (m22, m32) of a right-handed perspective projection; Metal depth runs 0...1.
    nonisolated static func unproject(_ projection: float4x4) -> SIMD2<Float>? {
        guard projection.columns.2.w == -1, projection.columns.3.w == 0 else { return nil }
        return SIMD2(projection.columns.2.z, projection.columns.3.z)
    }
}

extension Renderer {
    /// Decides whether this frame copies the scene depth, so the pass must store it.
    /// Runs before the frame uniforms, which tell the shaders whether the copy is bound.
    func planSceneDepthCopy(projection: float4x4) {
        waterDepth.unproject = WaterDepthState.unproject(projection)
        sceneProjection = projection
        let perspective = waterDepth.unproject != nil && !isRenderDebugActive
        waterDepth.waterReads = perspective && waterDepth.enabled && !scene.water.isEmpty
            && effectiveRenderLayers.contains(.water)
        planAmbientOcclusion()
        waterDepth.copies = waterDepth.waterReads || imageSpacePass.occlusion.runs
            || perspective && (softEffectsInView() || projectedDecalsDraw)
        waterDepth.reflects = waterDepth.waterReads && waterDepth.screenSpaceReflections
        waterDepth.copiesColour = waterDepth.waterReads
        planSnowSubsurface()
    }

    /// The scene pass splits after the opaque draw, for the depth copy or the snow.
    var splitsAfterOpaque: Bool {
        waterDepth.copies || imageSpacePass.snowSubsurface.runs
    }

    /// `FrameUniforms.sceneDepthUnproject`.
    var sceneDepthUnproject: SIMD4<Float> {
        let terms = waterDepth.unproject ?? .zero
        return SIMD4(terms.x, terms.y, waterDepth.copies ? 1 : 0, 0)
    }

    private func softEffectsInView() -> Bool {
        guard shadingTerms.contains(.softEffects) else { return false }
        let soft = UInt32(EffectFlag.soft.rawValue)
        let groups = frameDrawGroups.alphaTested.contains {
            $0.drawsBlended && ($0.material.effect?.flags ?? 0) & soft != 0
        }
        let particles = particlesEnabled && effectiveRenderLayers.contains(activeParticleLayer)
            && activeParticles.contains { $0.effect.softDepth > 0 }
        return groups || particles
    }

    /// The sun's share above the horizon; the water's sun terms scale by it. Interior
    /// water has no sun.
    private var waterSunVisibility: Float {
        activeLighting == nil ? frameCelestial?.sunAlpha ?? 1 : 0
    }

    private func updateWaterDrawUniforms(
        at cursor: (slot: Int, draw: Int),
        item: WaterDrawItem,
        depthBound: Bool,
        bound: WaterBoundMaps
    ) -> Int {
        let (slot, draw) = cursor
        let offset = Self.alignedDrawUniformsSize * (slot * drawUniformSlotCapacity + draw)
        let look = item.look
        let shading = look.shading
        let rings = waterRipples.live(at: animationTime)
        let multiplier = frameInput.weather?.waterMultiplier ?? SIMD3(repeating: 1)
        var uniforms = WaterDrawUniforms(
            modelMatrix: item.modelMatrix,
            shallowColor: look.shallowColor * multiplier,
            deepColor: look.deepColor * multiplier,
            reflectionColor: look.reflectionColor * multiplier,
            surface: SIMD4(
                shading.opacity, shading.fresnelAmount, shading.reflectivity,
                shading.sunSpecularPower
            ),
            depthAndSun: SIMD4(
                shading.sunSpecularMagnitude, shading.fogNear, shading.fogFar,
                depthBound ? 1 : 0
            ),
            windDirections: SIMD4(shading.windDirections * (.pi / 180), 0),
            windSpeeds: SIMD4(shading.windSpeeds, 0),
            uvScales: SIMD4(shading.uvScales, 0),
            amplitudes: SIMD4(shading.amplitudes, shading.noiseFalloff ?? -1),
            flowVelocity: shading.flowVelocity,
            depthUnproject: waterDepth.unproject ?? .zero,
            detail: SIMD4(
                shading.refractionMagnitude, shading.sunSparkleMagnitude,
                shading.sunSparklePower, bound.noise ? 1 : 0
            ),
            displacement: shading.displacement,
            rings: SIMD4(
                shading.displacementFalloff, 0, Float(rings.count),
                depthBound && waterDepth.copiesColour ? 1 : 0
            ),
            flow: SIMD4(
                bound.flow == nil ? 0 : 1, shading.flowMapScale,
                shading.flowBlendsNormals ? 1 : 0, shading.flowDepthNormals
            ),
            flowNeighbours: SIMD4(bound.flow ?? .zero, bound.cube ? 1 : 0),
            depthWeights: shading.depthWeights,
            chain: SIMD4(
                shading.reflectionNormalStrength, shading.fogAmount, waterSunVisibility, 0
            ),
            ripples: (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)
        )
        WaterRippleField.write(rings, into: &uniforms.ripples)
        unsafe drawUniformBuffer.contents().advanced(by: offset)
            .copyMemory(from: &uniforms, byteCount: MemoryLayout<WaterDrawUniforms>.size)
        return offset
    }

    /// Splits the pass so the snow subsurface pass can run, and so the water and the
    /// blended effects after it can read the depth drawn so far. False when the split
    /// cannot open its second encoder; the frame is then dropped.
    func splitAfterOpaque(
        descriptor: MTL4RenderPassDescriptor,
        frameOffset: Int,
        state: inout ScenePassState
    ) -> Bool {
        guard splitsAfterOpaque else { return true }
        guard
            let split = splitForSceneDepth(
                descriptor: descriptor, state: state, frameOffset: frameOffset
            )
        else { return false }
        state = split
        return true
    }

    /// Draws every water item, reading the scene depth copy when the frame made one.
    func encodeWater(items: [WaterDrawItem], state: inout ScenePassState) {
        guard !items.isEmpty, effectiveRenderLayers.contains(.water) else { return }
        let depthBound = waterDepth.waterReads
        state.encoder.setRenderPipelineState(
            isRenderDebugActive ? debugPipelines.water : waterPipeline
        )
        state.encoder.setDepthStencilState(waterDepthState)
        state.encoder.setStencilReferenceValue(MaterialDepthStates.stencilReference)
        for item in items {
            if let bounds = item.bounds, !state.frustum.intersects(bounds) {
                state.stats.culledInstances += 1
                continue
            }
            encodeWaterItem(item, depthBound: depthBound, state: &state)
        }
        state.encoder.setDepthStencilState(depthState)
    }

    private func encodeWaterItem(
        _ item: WaterDrawItem,
        depthBound: Bool,
        state: inout ScenePassState
    ) {
        let noise = recordTextures?.layers(item.look.shading.noiseTextures)
        if let noise {
            let slots: [TextureIndex] = [.surfaceNormal, .surfaceGlow, .surfaceDetail]
            for (map, index) in zip(noise, slots) {
                argumentTable.setTexture(map.gpuResourceID, index: index.rawValue)
            }
        }
        let flowMapped = bindFlowMaps(item)
        let cube = waterCubeMapsEnabled ? waterCubeFile(for: item) ?? runtimeWaterCube : nil
        argumentTable.setTexture(
            (cube ?? blackCube).gpuResourceID, index: TextureIndex.waterCubeMap.rawValue
        )
        let uniformOffset = updateWaterDrawUniforms(
            at: (state.slot, state.drawCursor), item: item, depthBound: depthBound,
            bound: WaterBoundMaps(noise: noise != nil, flow: flowMapped, cube: cube != nil)
        )
        state.drawCursor += 1
        state.stats.drawCalls += 1
        state.stats.drawnInstances += 1
        argumentTable.setAddress(
            item.mesh.vertexBuffer.gpuAddress,
            index: BufferIndex.vertices.rawValue
        )
        argumentTable.setAddress(
            drawUniformBuffer.gpuAddress + UInt64(uniformOffset),
            index: BufferIndex.drawUniforms.rawValue
        )
        state.encoder.setCullMode(.none)
        state.encoder.drawIndexedPrimitives(
            primitiveType: .triangle,
            indexCount: item.mesh.indexCount,
            indexType: .uint16,
            indexBuffer: item.mesh.indexBuffer.gpuAddress,
            indexBufferLength: item.mesh.indexBuffer.length
        )
    }

    /// Binds the cell's flow map and the flow noise; nil while either is missing. The
    /// result marks which of the east, south, and south-east flow maps are bound too.
    private func bindFlowMaps(_ item: WaterDrawItem) -> SIMD3<Float>? {
        guard
            let path = item.flowMap,
            let flowMap = recordTextures?.texture(path),
            let flowNoise = recordTextures?.texture(item.look.shading.flowNoiseTexture)
        else { return nil }
        argumentTable.setTexture(flowMap.gpuResourceID, index: TextureIndex.waterFlowMap.rawValue)
        argumentTable.setTexture(
            flowNoise.gpuResourceID, index: TextureIndex.waterFlowNoise.rawValue
        )
        let slots: [TextureIndex] = [.waterFlowEast, .waterFlowSouth, .waterFlowSouthEast]
        var bound = SIMD3<Float>.zero
        for (index, slot) in slots.enumerated() {
            // An unbound slot keeps this cell's map, so the shader always has a texture.
            let neighbour = index < item.flowNeighbours.count
                ? item.flowNeighbours[index].flatMap { recordTextures?.texture($0) } : nil
            bound[index] = neighbour == nil ? 0 : 1
            argumentTable.setTexture((neighbour ?? flowMap).gpuResourceID, index: slot.rawValue)
        }
        return bound
    }

    /// Ends the scene encoder, copies its depth, and opens a second encoder on the same
    /// color and depth with the copy bound.
    private func splitForSceneDepth(
        descriptor: MTL4RenderPassDescriptor,
        state: ScenePassState,
        frameOffset: Int
    ) -> ScenePassState? {
        guard
            let depth = descriptor.depthAttachment.texture,
            let colour = descriptor.colorAttachments[0].texture
        else {
            state.encoder.endEncoding()
            return nil
        }
        var copies = [ScenePassCopy(source: depth, target: \.waterDepth.copy, label: "Water")]
        waterDepth.snowColour = nil
        let snow = imageSpacePass.snowSubsurface.runs
        if waterDepth.copiesColour || snow {
            copies.append(
                ScenePassCopy(source: colour, target: \.waterDepth.colorCopy, label: "Water")
            )
        }
        let split = splitScenePass(
            descriptor: descriptor, state: state, frameOffset: frameOffset,
            split: ScenePassSplit(
                copies: copies, snowSubsurface: snow,
                ambientOcclusion: imageSpacePass.occlusion.runs
            )
        )
        if let copy = waterDepth.copy {
            argumentTable.setTexture(copy.gpuResourceID, index: TextureIndex.sceneDepth.rawValue)
        }
        bindWaterColour(waterDepth.snowColour ?? waterDepth.colorCopy)
        return split
    }

    private func bindWaterColour(_ colour: (any MTLTexture)?) {
        guard waterDepth.copiesColour, let colour else { return }
        argumentTable.setTexture(colour.gpuResourceID, index: TextureIndex.sceneColor.rawValue)
    }

    /// Copies the scene colour again, so the ground seen through water has the occlusion
    /// and the decals. Does nothing without water. False when the split failed.
    func refreshWaterColour(
        descriptor: MTL4RenderPassDescriptor, frameOffset: Int, state: inout ScenePassState
    ) -> Bool {
        guard waterDepth.copiesColour, let colour = descriptor.colorAttachments[0].texture
        else { return true }
        guard
            let split = splitScenePass(
                descriptor: descriptor, state: state, frameOffset: frameOffset,
                split: ScenePassSplit(copies: [
                    ScenePassCopy(source: colour, target: \.waterDepth.colorCopy, label: "Water")
                ])
            )
        else { return false }
        state = split
        if let copy = waterDepth.copy {
            argumentTable.setTexture(copy.gpuResourceID, index: TextureIndex.sceneDepth.rawValue)
        }
        bindWaterColour(waterDepth.colorCopy)
        return true
    }
}

/// Which of the water's optional maps a draw bound: the noise, the flow neighbours, and the
/// cube map.
struct WaterBoundMaps {
    let noise: Bool
    let flow: SIMD3<Float>?
    let cube: Bool
}
