// Draws the stars, the aurora, the sun glare, the sun, and the moons between the sky
// gradient and the cloud layers (docs/engine/celestial-sky.md "Drawing").

import Metal
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

extension Renderer {
    /// This frame's sky objects, only under a sky. A scene with its own light is in the sky
    /// dome mode: stars and moons, but no sun disc or glare (docs/engine/sky-modes.md).
    var frameCelestial: CelestialSky? {
        guard scene.sky != nil else { return nil }
        guard scene.lighting != nil else { return frameInput.celestial }
        return frameInput.celestial?.withoutSun()
    }

    /// The direction sunlight travels outdoors: the sun path when there is one.
    var exteriorSunTravelDirection: SIMD3<Float> {
        frameCelestial?.lightDirection ?? camera.sunDirection
    }

    /// Drains finished sky object loads and requests what this frame needs.
    func prepareCelestial() {
        guard let skyCelestial, let sky = frameCelestial else { return }
        let added = skyCelestial.prepare(sky)
        guard !added.isEmpty else { return }
        residencySet.addAllocations(added)
        residencySet.commit()
    }

    func encodeCelestial(state: inout ScenePassState) {
        guard let skyCelestial else { return }
        var drawer = SkyObjectDrawer(renderer: self, sky: skyCelestial, slot: state.slot)
        defer {
            skyCelestial.drawnObjectCount = drawer.drawn
            state.stats.drawCalls += drawer.drawn
        }
        guard let sky = frameCelestial else { return }
        advanceSunVisibility(skyCelestial, slot: state.slot, minimum: sky.minimumGlareScale)
        let weather = frameInput.weather
        let encoder = state.encoder
        if let stars = weather?.stars, simd_reduce_max(stars) > 0.001, sky.starsTimeFade > 0.001 {
            let rotation = float4x4(simd_quatf(angle: sky.starsAngle, axis: sky.starsAxis))
            let skyScale = frameInput.imageSpace.current(withScreenFade: false).hdr.skyScale
            let look = SkyMeshLook(
                rotation: rotation, tint: SIMD4(stars, sky.starsTimeFade),
                starsSkyScale: skyScale.isFinite ? simd_clamp(skyScale, 0, 8) : 0
            )
            drawer.mesh(sky.nightSkyModel, look, encoder)
        }
        for aurora in sky.auroras {
            let tint = SIMD4<Float>(1, 1, 1, aurora.alpha)
            let rotation = float4x4(simd_quatf(angle: aurora.yaw, axis: SIMD3(0, 0, 1)))
            drawer.mesh(aurora.model, SkyMeshLook(rotation: rotation, tint: tint), encoder)
        }
        if sky.sunAlpha > 0.001 {
            encodeSun(sky, drawer: &drawer, state: state)
        }
        for moon in sky.moons where moon.alpha > 0.001 {
            // The shadow paints the sky colour back over the stars behind the moon.
            let behind = simd_mix(
                weather?.skyLower ?? .zero, weather?.skyUpper ?? .zero,
                SIMD3(repeating: simd_clamp(moon.direction.z * 2, 0, 1))
            )
            drawer.card(SkyCard(
                texture: CelestialSky.moonShadowTexture, direction: moon.direction,
                halfSize: moon.halfSize, tint: SIMD4(behind, moon.alpha), mode: .alphaOnly
            ), encoder)
            // The moon adds its weather colour, dark by day, so a day moon is faint.
            drawer.card(SkyCard(
                texture: moon.texture, direction: moon.direction, halfSize: moon.halfSize,
                tint: SIMD4(weather?.moonGlare ?? SIMD3(repeating: 1), moon.alpha),
                mode: .additive
            ), encoder)
        }
    }
}

extension Renderer {
    /// The glare, sized by the sun's visibility, then the disc. Both add light. The glare's
    /// alpha is the weather's glare times the time fade; its colour is the glare colour x 2.
    private func encodeSun(
        _ sky: CelestialSky, drawer: inout SkyObjectDrawer, state: ScenePassState
    ) {
        let weather = frameInput.weather
        let minimum = sky.minimumGlareScale
        let visibility = drawer.sky.sunVisibility
        if visibility.showsGlare(minimum: minimum) {
            drawer.card(SkyCard(
                texture: sky.glareTexture, direction: sky.sunDirection,
                halfSize: CelestialSky.sunGlareHalfWidth * visibility.value / sky.sunDistance,
                tint: SIMD4(
                    (weather?.sunGlare ?? SIMD3(repeating: 1)) * Self.sunGlareColourScale,
                    sky.weatherGlare * sky.sunAlpha
                ),
                mode: .additive
            ), state.encoder)
        }
        let skyScale = frameInput.imageSpace.current(withScreenFade: false).hdr.skyScale
        drawer.card(SkyCard(
            texture: sky.sunTexture, direction: sky.sunDirection,
            halfSize: CelestialSky.sunDiscHalfWidth / sky.sunDistance,
            tint: SIMD4(weather?.sun ?? SIMD3(repeating: 1), sky.sunAlpha), mode: .additive,
            skyScale: skyScale.isFinite ? simd_clamp(skyScale, 0, 8) : 0
        ), state.encoder)
    }

    /// The game's INI multiplier on the glare colour.
    static let sunGlareColourScale: Float = 2

    /// Moves the sun's visibility by the hidden share the slot's last frame measured.
    private func advanceSunVisibility(_ sky: SkyCelestial, slot: Int, minimum: Float) {
        let hidden = sky.takeProbe(slot: slot)
        let now = animationTime
        defer { sky.lastProbeTime = now }
        guard let last = sky.lastProbeTime else { return }
        sky.sunVisibility.advance(
            hidden: hidden, minimum: minimum,
            seconds: now - last
        )
    }

    /// The scene pass counts the sun's test card into the slot's buffer.
    func withSunProbe(
        _ descriptor: MTL4RenderPassDescriptor,
        slot: Int
    ) -> MTL4RenderPassDescriptor {
        descriptor.visibilityResultBuffer = frameCelestial == nil
            ? nil : skyCelestial?.probeResults[slot]
        return descriptor
    }

    /// Counts the samples of the sun's test card twice: all of them, then only those where
    /// the world drawn so far leaves the sky open. The counts land in the slot's buffer.
    func encodeSunProbe(state: inout ScenePassState) {
        guard
            let skyCelestial, let sky = frameCelestial, sky.sunAlpha > 0.001,
            effectiveRenderLayers.contains(.sky), scene.sky != nil
        else { return }
        var drawer = SkyObjectDrawer(
            renderer: self, sky: skyCelestial, slot: state.slot,
            drawn: skyCelestial.drawnObjectCount
        )
        let card = SkyCard(
            texture: sky.sunTexture, direction: sky.sunDirection,
            halfSize: 0.04 * CelestialSky.sunDiscHalfWidth / sky.sunDistance,
            tint: .zero, mode: .probe
        )
        let encoder = state.encoder
        let stride = MemoryLayout<UInt64>.stride
        for (index, depth) in [skyCelestial.probeAll, skyCelestial.probeOpen].enumerated() {
            encoder.setDepthStencilState(depth)
            encoder.setVisibilityResultMode(.counting, offset: index * stride)
            drawer.card(card, encoder, pipeline: skyLayerPipelines.objects.probe)
        }
        encoder.setVisibilityResultMode(.disabled, offset: 0)
        encoder.setDepthStencilState(depthState)
        skyCelestial.drawnObjectCount = drawer.drawn
        state.stats.drawCalls += 2
    }
}

/// One camera-facing card: the sun, its glare, or a moon.
struct SkyCard {
    /// Relative to `textures\`.
    let texture: String?
    let direction: SIMD3<Float>
    let halfSize: Float
    let tint: SIMD4<Float>
    let mode: Mode
    /// The sun disc adds the image space sky scale; nil for every other card.
    var skyScale: Float?

    enum Mode {
        case additive, cover, alphaOnly, probe

        var flags: UInt32 {
            switch self {
            case .additive: UInt32(SkyObjectFlag.additive.rawValue)
            case .cover: 0
            case .alphaOnly: UInt32(SkyObjectFlag.alphaOnly.rawValue)
            case .probe: UInt32(SkyObjectFlag.probe.rawValue)
            }
        }
    }
}

/// How a sky mesh is turned and tinted; a star sky also takes the image space's sky scale.
struct SkyMeshLook {
    var rotation: float4x4
    var tint: SIMD4<Float>
    var starsSkyScale: Float?
}

/// Writes one uniform slot per draw and binds its textures.
struct SkyObjectDrawer {
    let renderer: Renderer
    let sky: SkyCelestial
    let slot: Int
    private(set) var drawn = 0

    mutating func mesh(
        _ model: String?, _ look: SkyMeshLook, _ encoder: any MTL4RenderCommandEncoder
    ) {
        guard let mesh = sky.mesh(key: model.flatMap(SkyCelestial.meshKey)) else { return }
        encoder.setRenderPipelineState(renderer.skyLayerPipelines.objects.mesh)
        renderer.argumentTable.setAddress(
            mesh.vertices.gpuAddress, index: BufferIndex.vertices.rawValue
        )
        for shape in mesh.shapes {
            guard let texture = sky.texture(key: shape.texture) else { continue }
            let palette = sky.texture(key: shape.palette)
            let shading = shape.shading(at: renderer.animationTime)
            let effect = RenderEffectMaterial(shading: shading.effect, palette: palette)
            var uniforms = SkyObjectUniforms()
            uniforms.uvTransform = shading.uvTransform
            uniforms.rotation = look.rotation
            uniforms.color = look.tint
            uniforms.falloff = effect.falloff
            uniforms.baseColor = effect.baseColor
            uniforms.baseColorScale = effect.baseColorScale
            uniforms.flags = UInt32(SkyObjectFlag.additive.rawValue)
            if let skyScale = look.starsSkyScale {
                uniforms.flags |= UInt32(SkyObjectFlag.stars.rawValue)
                uniforms.skyScale = skyScale
            }
            // The sky has no scene depth or light to fade or tint by.
            let unused = EffectFlag.soft.rawValue | EffectFlag.lit.rawValue
                | EffectFlag.externalEmittance.rawValue
            uniforms.effectFlags = effect.flags & ~UInt32(unused)
            guard bind(&uniforms, texture: texture, palette: palette) else { return }
            let stride = MemoryLayout<UInt32>.stride
            encoder.drawIndexedPrimitives(
                primitiveType: .triangle,
                indexCount: shape.indices.count,
                indexType: .uint32,
                indexBuffer: mesh.indices.gpuAddress + UInt64(shape.indices.lowerBound * stride),
                indexBufferLength: shape.indices.count * stride
            )
        }
    }

    mutating func card(
        _ card: SkyCard, _ encoder: any MTL4RenderCommandEncoder,
        pipeline: (any MTLRenderPipelineState)? = nil
    ) {
        guard let texture = sky.texture(key: card.texture.flatMap(SkyCelestial.textureKey))
        else { return }
        let direction = simd_normalize(card.direction)
        let worldUp = abs(direction.z) > 0.99 ? SIMD3<Float>(0, 1, 0) : SIMD3<Float>(0, 0, 1)
        let right = simd_normalize(simd_cross(direction, worldUp))
        let up = simd_cross(right, direction)
        var uniforms = SkyObjectUniforms()
        uniforms.color = card.tint
        uniforms.center = SIMD4(direction, card.halfSize)
        uniforms.right = SIMD4(right, 0)
        uniforms.up = SIMD4(up, 0)
        uniforms.flags = card.mode.flags
        if let skyScale = card.skyScale {
            uniforms.flags |= UInt32(SkyObjectFlag.sun.rawValue)
            uniforms.skyScale = skyScale
        }
        encoder.setRenderPipelineState(pipeline ?? renderer.skyLayerPipelines.objects.card)
        guard bind(&uniforms, texture: texture, palette: nil) else { return }
        encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 6)
    }

    /// False once this frame's uniform slots are spent.
    private mutating func bind(
        _ uniforms: inout SkyObjectUniforms, texture: any MTLTexture, palette: any MTLTexture?
    ) -> Bool {
        guard drawn < SkyCelestial.maximumDraws else { return false }
        let offset = SkyCelestial.uniformStride * (slot * SkyCelestial.maximumDraws + drawn)
        unsafe sky.uniforms.contents().advanced(by: offset)
            .copyMemory(from: &uniforms, byteCount: MemoryLayout<SkyObjectUniforms>.size)
        let table = renderer.argumentTable
        table.setAddress(
            sky.uniforms.gpuAddress + UInt64(offset), index: BufferIndex.drawUniforms.rawValue
        )
        table.setTexture(texture.gpuResourceID, index: TextureIndex.diffuse.rawValue)
        table.setTexture(
            (palette ?? texture).gpuResourceID, index: TextureIndex.effectPalette.rawValue
        )
        drawn += 1
        return true
    }
}
