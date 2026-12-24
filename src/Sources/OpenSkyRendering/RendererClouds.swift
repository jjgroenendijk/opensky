// Draws the weather's cloud layers over the sky gradient, each on its dome shape.

import Metal
import OpenSkyRenderCore
import OpenSkyShaderTypes
import simd

extension Renderer {
    /// The layers this frame draws: only under a sky, the sky dome mode included.
    var frameCloudLayers: [ResolvedCloudLayer] {
        guard cloudsEnabled, drawsWeatherSky else { return [] }
        return frameInput.weather?.clouds ?? []
    }

    /// Drains finished cloud loads and requests the layers the weather needs now.
    func prepareClouds() {
        guard let skyClouds else { return }
        let added = skyClouds.prepare(frameCloudLayers)
        guard !added.isEmpty else { return }
        residencySet.addAllocations(added)
        residencySet.commit()
    }

    func encodeClouds(state: inout ScenePassState) {
        guard let skyClouds, let dome = skyClouds.dome else { return }
        let layers = frameCloudLayers.filter { $0.alpha > 0.001 }
        let lift = lightScales.skyLift
        var drawn = 0
        state.encoder.setRenderPipelineState(skyLayerPipelines.clouds)
        argumentTable.setAddress(dome.vertices.gpuAddress, index: BufferIndex.vertices.rawValue)
        for layer in layers where drawn < SkyClouds.maximumDraws {
            guard
                dome.shapes.indices.contains(layer.layer),
                let texture = skyClouds.texture(layer.texture)
            else { continue }
            let offset = SkyClouds.uniformStride
                * (state.slot * SkyClouds.maximumDraws + drawn)
            let fade = layer.fadeTexture.flatMap { skyClouds.texture($0) }
            var uniforms = CloudLayerUniforms(
                colorAlpha: SIMD4(layer.color * EyeAdaptation.sceneScale, layer.alpha),
                uvOffset: skyClouds.drift.offset(layer: layer.layer),
                lift: lift,
                fadeShare: fade == nil ? 0 : layer.fadeShare
            )
            unsafe skyClouds.uniforms.contents().advanced(by: offset)
                .copyMemory(from: &uniforms, byteCount: MemoryLayout<CloudLayerUniforms>.size)
            argumentTable.setAddress(
                skyClouds.uniforms.gpuAddress + UInt64(offset),
                index: BufferIndex.drawUniforms.rawValue
            )
            argumentTable.setTexture(texture.gpuResourceID, index: TextureIndex.diffuse.rawValue)
            argumentTable.setTexture(
                (fade ?? texture).gpuResourceID, index: TextureIndex.cloudFade.rawValue
            )
            let shape = dome.shapes[layer.layer]
            let stride = MemoryLayout<UInt32>.stride
            state.encoder.drawIndexedPrimitives(
                primitiveType: .triangle,
                indexCount: shape.count,
                indexType: .uint32,
                indexBuffer: dome.indices.gpuAddress + UInt64(shape.lowerBound * stride),
                indexBufferLength: shape.count * stride
            )
            drawn += 1
            state.stats.drawCalls += 1
        }
        skyClouds.drawnLayerCount = drawn
    }
}
