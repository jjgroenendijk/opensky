// Renderer precipitation setup, per-frame feed, record textures, and the draw.

public import Metal
import OpenSkyFormatsCore
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes

extension Renderer {
    public static func makeInitialScene(
        device: any MTLDevice,
        requested: RenderScene?
    ) throws -> (RenderScene, PrecipitationVolume) {
        let scene = try requested ?? DemoScene.build(device: device)
        return try (scene, PrecipitationVolume(device: device))
    }

    /// Moves what the weather's wind carries: the drops and the noise of the light shafts.
    func updatePrecipitation(deltaTime: Float) {
        imageSpacePass.volumetricLight.drift.advance(
            volumetricLight.clamped, wind: frameInput.wind, deltaTime: deltaTime
        )
        precipitation.update(PrecipitationUpdate(
            cameraPosition: frameInput.view.position,
            cameraForward: frameInput.view.forward,
            state: frameInput.weather?.precipitation ?? .none,
            draws: precipitation.draws,
            leading: frameInput.leadingPrecipitation,
            wind: frameInput.wind,
            deltaTime: deltaTime,
            exterior: drawsWeatherSky && sceneLighting == nil,
            enabled: precipitationEnabled,
            roofAbove: precipitationCameraRoofCheck ? frameInput.roofAbove : nil
        ))
        preparePrecipitationTextures()
    }

    /// Gives each box its record's `ICON` texture once it loads; until then, and for a
    /// record without one, the box keeps the generated particle.
    private func preparePrecipitationTextures() {
        guard let recordTextures else { return }
        for field in precipitation.fields where !field.hasRecordTexture {
            guard let look = field.particles.look else { continue }
            residencySet.addAllocations(recordTextures.prepare([look.dataPath], usage: .color))
            if let texture = recordTextures.texture(look.dataPath) {
                field.texture = texture
                field.hasRecordTexture = true
            }
        }
        residencySet.commit()
    }

    /// The game hides rain per drop with its occlusion map; this whole-volume check under
    /// the camera stands in only when the option is on and the GPU could not build the map.
    private var precipitationCameraRoofCheck: Bool {
        precipitationOcclusionEnabled && auxiliaryShadowUnavailable
    }

    /// One alpha-blended instanced draw per box: streaks for rain, billboards for snow.
    func encodePrecipitation(state: inout ScenePassState) {
        let items = precipitation.drawItems
        guard precipitationEnabled, effectiveRenderLayers.contains(.particles), !items.isEmpty
        else { return }
        state.encoder.setDepthStencilState(waterDepthState)
        state.encoder.setStencilReferenceValue(MaterialDepthStates.stencilReference)
        state.encoder.setTriangleFillMode(.fill)
        defer { state.encoder.setTriangleFillMode(state.fillMode) }
        let effect = ReactiveParticleDraw.Effect(
            uniforms: precipitation.prepareEffect(slot: state.slot),
            lights: pointLightBuffer.gpuAddress,
            palette: streamedBinding(items[0].texture)
        )
        for item in items {
            let (address, count) = precipitation.prepareBuffer(item, slot: state.slot)
            guard count > 0 else { continue }
            let pipelines = item.drawsStreaks ? ribbonPipelines : particlePipelines
            state.encoder.setRenderPipelineState(pipelines.pipeline(for: .alpha))
            argumentTable.setAddress(address, index: BufferIndex.particleInstances.rawValue)
            let texture = streamedBinding(item.texture)
            argumentTable.setTexture(texture, index: TextureIndex.diffuse.rawValue)
            let bound = ReactiveParticleDraw.Effect(
                uniforms: effect.uniforms, lights: effect.lights, palette: texture
            )
            bind(bound)
            if upscale.isTemporal {
                upscale.reactiveDraws.append(ReactiveParticleDraw(
                    ribbons: item.drawsStreaks, instances: address, count: count,
                    texture: texture, effect: bound
                ))
            }
            state.encoder.setCullMode(.none)
            state.encoder.drawPrimitives(
                primitiveType: .triangle, vertexStart: 0, vertexCount: 6, instanceCount: count
            )
            state.stats.drawCalls += 1
            state.stats.drawnInstances += count
        }
    }
}
