// SWF display-list encode: draws the movie's frame-1 commands over the 3D frame,
// before the dev UI. Each draw has a 256-byte uniform slot with the combined
// transform, fill mapping, and CXFORM. Shapes use the movie's twip-space vertex
// buffer; text uses the glyph-quad ring. Clip layers use a counting stencil.

import Metal
import MetalKit
public import OpenSkyFormatsSWF
import OpenSkyRenderCore
import OpenSkyShaderTypes
import simd

extension Renderer {
    /// SWF layer A/B toggle. Off -> the layer encodes nothing and the frame
    /// matches a no-movie baseline exactly.
    public var swfEnabled: Bool {
        get { swf.enabled }
        set { swf.enabled = newValue }
    }

    /// Hides the HUD layer and keeps the others, as a loading screen hides the HUD
    /// under its own movie.
    public var swfHUDHidden: Bool {
        get { swf.hudHidden }
        set { swf.hudHidden = newValue }
    }

    /// Centered SWF presentation scale. The HUD acceptance readout uses this for
    /// live A/B checks without mutating the movie's display list.
    public var swfScale: Float {
        get { swf.scale }
        set {
            let finite = newValue.isFinite ? newValue : 1
            swf.scale = max(0.5, min(2, finite))
        }
    }

    /// Alpha over the HUD layer, 0 to 1: the HUD Opacity setting.
    public var swfOpacity: Float {
        get { swf.opacity }
        set { swf.opacity = newValue.isFinite ? min(max(newValue, 0), 1) : 1 }
    }

    /// Resolves `$TOKEN` text in every movie started after it is set.
    public var swfTextTranslator: ((String) -> String)? {
        get { swf.textTranslator }
        set {
            swf.textTranslator = newValue
            swf.runtime?.textTranslator = newValue
        }
    }

    /// Plays a menu movie's `PlaySound` descriptor; nil means `PlayOKSound`.
    /// Applies to movies started after it is set.
    public var swfSoundPlayer: (@MainActor (String?) -> Void)? {
        get { swf.soundPlayer }
        set { swf.soundPlayer = newValue }
    }

    /// Connected gamepads, told to every running and later movie. A gamepad
    /// switches the movies' button art to the gamepad platform.
    public var swfGamepadCount: Int {
        get { swf.gamepadCount }
        set {
            swf.gamepadCount = newValue
            swf.runtime?.setGamepadCount(newValue)
            swf.overlay?.runtime.setGamepadCount(newValue)
            swf.hud?.runtime.setGamepadCount(newValue)
        }
    }

    /// The movie package assigned via `setSWFMovie`; nil -> no SWF draws.
    var swfScene: SWFMovieScene? {
        swf.movie?.scene
    }

    /// SWF draw accounting from the most recently encoded frame.
    public var lastSWFDrawStats: SWFDrawStats {
        swf.lastDrawStats
    }

    /// Assigns (or clears) the movie the SWF layer renders. Builds the GPU
    /// package synchronously; the old package's allocations retire once
    /// in-flight frames drain. Main thread, between frames, like `setScene`.
    public func setSWFMovie(_ scene: SWFMovieScene?) throws {
        purgeRetiredResources()
        // A new movie invalidates any runtime driving the old one; the caller
        // starts a fresh one with `startSWFRuntime()`.
        swf.runtime = nil
        let old = swf.movie
        if let scene {
            swf.generation += 1
            let resources = try SWFMovieResources(
                device: device, scene: scene, generation: swf.generation
            )
            swf.movie = resources
            residencySet.addAllocations(resources.residencyAllocations)
            residencySet.commit()
        } else {
            swf.movie = nil
        }
        if let old {
            retireAllocations(old.residencyAllocations)
            releaseSWFGlyphs(generation: old.generation)
        }
    }

    /// Hands one released movie's glyph cells back to the shared atlas, so swapped
    /// movies do not fill it. Safe between frames: both passes re-query the atlas,
    /// and the bumped revision re-uploads the texture.
    func releaseSWFGlyphs(generation: Int) {
        uiResources.glyphAtlas.releaseSWFGlyphs { fontKey in
            SWFMovieResources.TextPlanner.generation(forFontKey: fontKey) == generation
        }
    }

    /// Draws the layers over the finished picture, at the frame size, also when the scene
    /// was upscaled. The interface scene's model stands on the menu movie, or under it in the
    /// magic menu, and always under the overlay movie. The dev UI comes last, so its
    /// readouts stay on top.
    func encodeScreenLayers(descriptor: MTL4RenderPassDescriptor, state: inout ScenePassState) {
        encodeScreenBlood(descriptor: descriptor, state: &state)
        var stats = swf.preparedStats
        let coveringMenu = effects.bookModel.isUnderMenu ? swf.preparedMenuIndex : nil
        for (index, frame) in swf.preparedFrames.enumerated() {
            if index == coveringMenu {
                encodeBookModel(descriptor: descriptor, state: &state)
            }
            encodeSWFFrame(frame, subframe: 0, state: &state, stats: &stats)
        }
        if coveringMenu == nil {
            encodeBookModel(descriptor: descriptor, state: &state)
        }
        if let overlay = swf.preparedOverlay {
            encodeSWFFrame(overlay, subframe: 0, state: &state, stats: &stats)
        }
        swf.lastDrawStats = stats
        encodeMovie(descriptor: descriptor, state: &state)
        encodeUI(descriptor: descriptor, state: &state)
    }

    /// Builds the movies of this picture and draws their filtered layers, before the scene
    /// pass that mixes them in.
    func prepareSWFFrames(target: MTL4RenderPassDescriptor, slot: Int) {
        swf.preparedFrames = []
        swf.preparedOverlay = nil
        swf.preparedMenuIndex = nil
        swf.preparedStats = SWFDrawStats()
        let texture = target.colorAttachments[0].texture
        let viewport = SIMD2<Float>(Float(texture?.width ?? 0), Float(texture?.height ?? 0))
        guard swf.enabled, viewport.x > 0, viewport.y > 0 else { return }
        var movies: [(movie: SWFMovieResources, opacity: Float)] = []
        if !swf.hudHidden, let hud = swf.hud?.movie {
            movies.append((hud, swf.opacity))
        }
        if !drawsMenuMovieToBookPages, let menu = swf.movie {
            swf.preparedMenuIndex = movies.count
            movies.append((menu, 1))
        }
        if let overlay = swf.overlay?.movie {
            movies.append((overlay, 1))
        }
        var packer = SWFLayerPacker(size: swfLayerSize(for: movies.map(\.movie), view: viewport))
        for movie in movies {
            let frame = buildSWFFrame(
                movie, viewport: viewport, contentScale: swf.scale, packer: packer
            )
            packer = frame.packer
            swf.preparedFrames.append(frame)
        }
        for (index, frame) in swf.preparedFrames.enumerated() {
            encodeSWFLayers(
                frame, at: SWFRingPlace(subframe: 0, slot: slot), clears: index == 0,
                stats: &swf.preparedStats
            )
        }
        if swf.overlay != nil {
            swf.preparedOverlay = swf.preparedFrames.popLast()
        }
    }

    /// The draws of the movie's current command stream, built on the CPU, so a caller can
    /// build several states of one movie in a frame and encode them later.
    func buildSWFFrame(
        _ layer: (movie: SWFMovieResources, opacity: Float), viewport: SIMD2<Float>,
        contentScale: Float, packer: SWFLayerPacker
    ) -> SWFFrameBuilder {
        var frame = SWFFrameBuilder(
            movie: layer.movie,
            viewport: viewport,
            contentScale: contentScale,
            glyphAtlas: uiResources.glyphAtlas,
            packer: packer
        )
        frame.opacity = layer.opacity
        frame.build()
        if frame.packer.isFull {
            swf.layerTextures?.isFull = true
        }
        return frame
    }

    /// Encodes a built frame, whose data `encodeSWFLayers` wrote, into the open pass.
    func encodeSWFFrame(
        _ frame: SWFFrameBuilder, subframe: Int, state: inout ScenePassState,
        stats: inout SWFDrawStats
    ) {
        let place = SWFRingPlace(subframe: subframe, slot: state.slot)
        guard !frame.ops.isEmpty, let ring = place.ring(of: frame.movie) else { return }
        encodeSWFOps(
            frame.ops, of: SWFFrameData(frame: frame, ring: ring), encoder: state.encoder,
            stats: &stats
        )
    }

    func writeSWFFrameData(frame: SWFFrameBuilder, movie: SWFMovieResources, slot: Int) {
        let uniformStride = Self.alignedSWFUniformsSize
        let uniformBase = slot * max(1, movie.drawCapacity) * uniformStride
        let contents = unsafe movie.uniformBuffer.contents()
        for (index, uniforms) in frame.uniforms.enumerated() {
            let place = unsafe contents.advanced(by: uniformBase + index * uniformStride)
            switch uniforms {
            case let .draw(draw):
                unsafe place.storeBytes(of: draw, as: SWFDrawUniforms.self)
            case let .layer(layer):
                unsafe place.storeBytes(of: layer, as: SWFLayerUniforms.self)
            }
        }
        let glyphBase = slot * max(1, movie.glyphQuadCapacity) * 6
            * MemoryLayout<SWFVertex>.stride
        frame.glyphVertices.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            unsafe movie.glyphVertexBuffer.contents().advanced(by: glyphBase)
                .copyMemory(from: base, byteCount: bytes.count)
        }
    }

    func encodeSWFOps(
        _ ops: [SWFDrawOp],
        of data: SWFFrameData,
        encoder: any MTL4RenderCommandEncoder,
        stats: inout SWFDrawStats
    ) {
        let movie = data.frame.movie
        encoder.setCullMode(.none)
        argumentTable.setTexture(
            uiResources.atlasTexture.gpuResourceID, index: TextureIndex.uiAtlas.rawValue
        )
        argumentTable.setSamplerState(
            uiResources.sampler.gpuResourceID, index: SamplerIndex.uiAtlas.rawValue
        )
        argumentTable.setSamplerState(
            swf.repeatSampler.gpuResourceID, index: SamplerIndex.swfRepeat.rawValue
        )
        for op in ops {
            guard setSWFState(of: op, encoder: encoder) else { continue }
            if op.isMask {
                stats.maskDraws += 1
            }
            bindSWFData(of: op, in: data)
            bindSWFPictures(of: op, movie: movie)
            encoder.drawPrimitives(
                primitiveType: .triangle,
                vertexStart: op.vertexStart,
                vertexCount: op.vertexCount
            )
            stats.drawCalls += 1
            stats.triangles += op.vertexCount / 3
            stats.glyphs += op.glyphCount
        }
    }

    /// The pipeline and stencil state of one draw; false when it cannot draw.
    private func setSWFState(
        of op: SWFDrawOp, encoder: any MTL4RenderCommandEncoder
    ) -> Bool {
        switch op.kind {
        case let .content(clipCount, _):
            encoder.setRenderPipelineState(swf.contentPipeline)
            encoder.setDepthStencilState(swf.contentDepthState)
            encoder.setStencilReferenceValue(UInt32(clamping: clipCount))
        case let .layer(clipCount, _):
            guard let pipelines = swf.layerPipelines else { return false }
            encoder.setRenderPipelineState(pipelines.mix)
            encoder.setDepthStencilState(swf.contentDepthState)
            encoder.setStencilReferenceValue(UInt32(clamping: clipCount))
        case .maskIncrement:
            encoder.setRenderPipelineState(swf.maskPipeline)
            encoder.setDepthStencilState(swf.maskIncrementState)
        case .maskDecrement:
            encoder.setRenderPipelineState(swf.maskPipeline)
            encoder.setDepthStencilState(swf.maskDecrementState)
        }
        return true
    }

    /// The draw's vertices and its uniform slot.
    func bindSWFData(of op: SWFDrawOp, in data: SWFFrameData) {
        let movie = data.frame.movie, ring = data.ring
        let uniformStride = Self.alignedSWFUniformsSize
        let uniformBase = ring * max(1, movie.drawCapacity) * uniformStride
        let glyphBase = ring * max(1, movie.glyphQuadCapacity) * 6
            * MemoryLayout<SWFVertex>.stride
        let vertexBuffer = op.usesGlyphBuffer ? movie.glyphVertexBuffer : movie.vertexBuffer
        argumentTable.setAddress(
            vertexBuffer.gpuAddress + UInt64(op.usesGlyphBuffer ? glyphBase : 0),
            index: BufferIndex.swfVertices.rawValue
        )
        argumentTable.setAddress(
            movie.uniformBuffer.gpuAddress
                + UInt64(uniformBase + op.uniformIndex * uniformStride),
            index: BufferIndex.swfUniforms.rawValue
        )
    }

    private func bindSWFPictures(of op: SWFDrawOp, movie: SWFMovieResources) {
        var picture = op.bitmapId.flatMap { movie.bitmaps[$0]?.texture } ?? swf.whiteTexture
        var ramp = movie.gradientTexture ?? swf.fallbackRamp
        if case let .layer(_, source) = op.kind, let textures = swf.layerTextures {
            picture = textures.content(source)
            ramp = textures.blurred
        }
        argumentTable.setTexture(picture.gpuResourceID, index: TextureIndex.swfBitmap.rawValue)
        argumentTable.setTexture(ramp.gpuResourceID, index: TextureIndex.swfGradient.rawValue)
    }
}
