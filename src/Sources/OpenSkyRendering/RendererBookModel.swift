// The renderer's half of the 3D book: the page pass before the scene pass, and the book
// drawn after the first-person arms, in the front of the depth range, so the world never
// cuts into it. See docs/engine/books.md#the-3d-book.

@preconcurrency @unsafe public import Metal
public import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

extension Renderer {
    /// The depth share the book draws into, nearer than the first-person arms' 0.02.
    static let bookDepthSlice: Float = 0.005

    /// Four page targets as high as the screen, in the frame's colour format, so the SWF
    /// pipelines draw into them.
    public func makeBookPageTargets(
        paper: (any MTLTexture)?, textRect: SIMD4<Float>
    ) throws -> BookPageTargets {
        let side = max(64, effects.bookModel.screenHeight)
        let colour = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: colorPixelFormat, width: side, height: side, mipmapped: false
        )
        colour.usage = [.renderTarget, .shaderRead]
        colour.storageMode = .private
        let pages = try (0 ..< BookPageTargets.count).map { index -> any MTLTexture in
            guard let texture = device.makeTexture(descriptor: colour) else {
                throw RendererError.bufferAllocationFailed
            }
            texture.label = "BookPage\(index)"
            return texture
        }
        let depth = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .depth32Float_stencil8, width: side, height: side, mipmapped: false
        )
        depth.usage = .renderTarget
        depth.storageMode = .private
        guard let depthStencil = device.makeTexture(descriptor: depth) else {
            throw RendererError.bufferAllocationFailed
        }
        depthStencil.label = "BookPageStencil"
        return BookPageTargets(
            pages: pages, depthStencil: depthStencil, paper: paper, textRect: textRect
        )
    }

    /// Shows the book, or hides it with nil. The old book's allocations retire once the
    /// frames that use them drain.
    public func setBookModel(_ rig: (any RenderRig)?, pages: BookPageTargets?) throws {
        let layer = effects.bookModel
        let retiring = layer.allocations
        layer.rig = rig
        layer.pages = pages
        layer.nextPage = nil
        layer.lastPageDrawn = nil
        layer.takesMenuMovie = pages != nil
        if rig == nil {
            layer.lights = []
            layer.camera = nil
        }
        try growRings(
            drawCount: scene.drawCount + rigDrawCount + effects.scene.drawCount,
            instanceCount: scene.instanceCount + rigInstanceCount + effects.scene.instanceCount
        )
        let added = layer.allocations
        if !added.isEmpty {
            residencySet.addAllocations(added)
            residencySet.commit()
        }
        retireAllocations(retiring)
    }

    public var isBookModelShown: Bool {
        effects.bookModel.rig != nil
    }

    /// The book's own lights, in the book scene.
    public var bookModelLights: [RenderPointLight] {
        get { effects.bookModel.lights }
        set { effects.bookModel.lights = effects.bookModel.rig == nil ? [] : newValue }
    }

    /// The camera the book draws with; nil draws no book.
    public var bookModelCamera: BookModelCamera? {
        get { effects.bookModel.camera }
        set { effects.bookModel.camera = newValue }
    }

    /// The page target the next frame draws the menu movie into.
    public func drawBookPage(_ index: Int) {
        guard
            effects.bookModel.pages != nil, effects.bookModel.takesMenuMovie,
            (0 ..< BookPageTargets.count).contains(index)
        else {
            return
        }
        effects.bookModel.nextPage = index
    }

    public var lastBookPageDrawn: Int? {
        effects.bookModel.lastPageDrawn
    }

    /// While the book has page targets, the menu movie draws into them, not to the screen.
    var drawsMenuMovieToBookPages: Bool {
        effects.bookModel.pages != nil && effects.bookModel.takesMenuMovie
    }

    /// Fills one page target with the paper, then draws the movie stage into its text
    /// rectangle. Runs in its own pass before the scene pass samples the page.
    func encodeBookPage(slot: Int) {
        let layer = effects.bookModel
        guard
            let index = layer.nextPage, let pages = layer.pages, layer.takesMenuMovie,
            let movie = swf.movie
        else {
            return
        }
        layer.nextPage = nil
        let target = pages.pages[index]
        let descriptor = Self.bookPagePass(target: target, depthStencil: pages.depthStencil)
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            return
        }
        encoder.label = "BookPage"
        encoder.setArgumentTable(argumentTable, stages: [.vertex, .fragment])
        if let paper = pages.paper {
            encoder.setRenderPipelineState(layer.paperPipeline)
            encoder.setDepthStencilState(layer.paperDepthState)
            encoder.setCullMode(.none)
            argumentTable.setTexture(paper.gpuResourceID, index: TextureIndex.diffuse.rawValue)
            argumentTable.setSamplerState(
                sampler.gpuResourceID, index: SamplerIndex.trilinear.rawValue
            )
            encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 3)
        }
        let side = Float(target.width)
        let rect = pages.textRect * side
        encoder.setViewport(MTLViewport(
            originX: Double(rect.x), originY: Double(rect.y), width: Double(rect.z),
            height: Double(rect.w), znear: 0, zfar: 1
        ))
        var state = ScenePassState(
            encoder: encoder, slot: slot, frustum: Frustum(viewProjection: matrix_identity_float4x4)
        )
        var stats = SWFDrawStats()
        encodeSWFMovie(
            (movie, 1), viewport: SIMD2(rect.z, rect.w), contentScale: 1, state: &state,
            stats: &stats
        )
        encoder.barrier(
            afterStages: .fragment,
            beforeQueueStages: .fragment,
            visibilityOptions: .device
        )
        encoder.endEncoding()
        layer.lastPageDrawn = index
    }

    /// A pass that clears the page to white and clears its own depth and stencil, which
    /// the movie's masks use.
    private static func bookPagePass(
        target: any MTLTexture, depthStencil: any MTLTexture
    ) -> MTL4RenderPassDescriptor {
        let descriptor = MTL4RenderPassDescriptor()
        descriptor.colorAttachments[0].texture = target
        descriptor.colorAttachments[0].loadAction = .clear
        descriptor.colorAttachments[0].clearColor = MTLClearColor(
            red: 1,
            green: 1,
            blue: 1,
            alpha: 1
        )
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.depthAttachment.texture = depthStencil
        descriptor.depthAttachment.loadAction = .clear
        descriptor.depthAttachment.storeAction = .dontCare
        descriptor.stencilAttachment.texture = depthStencil
        descriptor.stencilAttachment.loadAction = .clear
        descriptor.stencilAttachment.clearStencil = 0
        descriptor.stencilAttachment.storeAction = .dontCare
        return descriptor
    }

    /// Draws the book into the front depth slice, after the first-person arms, with the
    /// book camera and the book's lights.
    func encodeBookModel(descriptor: MTL4RenderPassDescriptor, state: inout ScenePassState) {
        let layer = effects.bookModel
        guard
            let rig = layer.rig, let camera = layer.camera, effects.loadingCover == nil,
            let target = descriptor.colorAttachments[0].texture
        else { return }
        let width = Double(target.width)
        let height = Double(target.height)
        let frameOffset = bindBookFrameUniforms(camera, slot: state.slot)
        let worldFrustum = state.frustum
        state.frustum = Frustum(viewProjection: camera.viewProjection)
        layer.isDrawing = true
        state.encoder.setViewport(MTLViewport(
            originX: 0, originY: 0, width: width, height: height,
            znear: 0, zfar: Double(Self.bookDepthSlice)
        ))
        state.materialDepth = .writes
        encode(
            groups: rig.render.opaque,
            pipelines: GroupPipelines(
                staticMesh: opaquePipeline, skinned: skinnedOpaquePipeline,
                morphedSkinned: morphedSkinnedOpaquePipeline
            ),
            state: &state
        )
        encode(
            groups: rig.render.alphaTested,
            pipelines: GroupPipelines(
                staticMesh: alphaTestPipeline, skinned: skinnedAlphaTestPipeline,
                morphedSkinned: morphedSkinnedAlphaTestPipeline
            ),
            state: &state
        )
        endMaterialDrawState(state: &state)
        layer.isDrawing = false
        state.frustum = worldFrustum
        argumentTable.setAddress(
            frameUniformBuffer.gpuAddress + UInt64(frameOffset),
            index: BufferIndex.frameUniforms.rawValue
        )
        state.encoder.setViewport(MTLViewport(
            originX: 0, originY: 0, width: width, height: height, znear: 0, zfar: 1
        ))
    }

    /// Copies this frame's uniforms for the book: the book camera, and no sun, ambient,
    /// shadow, fog, or reflection, because the book scene has only its own lights.
    /// Returns the world's offset, to bind back after the book.
    private func bindBookFrameUniforms(_ camera: BookModelCamera, slot: Int) -> Int {
        let offset = Self.alignedFrameUniformsSize * slot
        var uniforms = unsafe frameUniformBuffer.contents().advanced(by: offset)
            .load(as: FrameUniforms.self)
        uniforms.viewProjectionMatrix = camera.viewProjection
        uniforms.cameraPosition = camera.eye
        uniforms.cameraForward = camera.forward
        uniforms.cameraRight = camera.right
        uniforms.cameraUp = camera.up
        uniforms.sunColor = .zero
        uniforms.ambientColor = .zero
        uniforms.directionalAmbientPositiveX = .zero
        uniforms.directionalAmbientNegativeX = .zero
        uniforms.directionalAmbientPositiveY = .zero
        uniforms.directionalAmbientNegativeY = .zero
        uniforms.directionalAmbientPositiveZ = .zero
        uniforms.directionalAmbientNegativeZ = .zero
        uniforms.fogEnabled = 0
        uniforms.shadowsEnabled = 0
        uniforms.focusShadowCount = 0
        uniforms.screenSpaceReflections = 0
        let buffer = effects.bookModel.uniformBuffer
        unsafe buffer.contents().advanced(by: offset)
            .copyMemory(from: &uniforms, byteCount: MemoryLayout<FrameUniforms>.size)
        argumentTable.setAddress(
            buffer.gpuAddress + UInt64(offset), index: BufferIndex.frameUniforms.rawValue
        )
        return offset
    }
}
