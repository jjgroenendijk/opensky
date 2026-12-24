// Draws the filtered and blended layers of the SWF movies into their shared textures, before
// the pass that mixes them into the picture. See
// docs/opensky/ui/swf-layer.md#filters-and-blend-modes.

import Metal
import OpenSkyFormatsCore
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

struct SWFLayerPipelines {
    /// The first half of a blur.
    let blur: any MTLRenderPipelineState
    /// The rest of the filter, and the blend mode.
    let mix: any MTLRenderPipelineState
}

/// The pictures of the layers. A layer inside another one draws into the other content
/// texture, because a pass cannot read the texture it draws into.
nonisolated final class SWFLayerTextures {
    enum Content: Equatable, Sendable {
        case first, second
    }

    static let smallest = 2048

    let size: SIMD2<Int>
    let first: any MTLTexture
    let second: any MTLTexture
    let blurred: any MTLTexture
    let stencil: any MTLTexture
    /// A layer found no room, so the next frame takes larger textures.
    var isFull = false
    /// The content textures this picture has drawn into already.
    private var used: [Content] = []

    init(device: any MTLDevice, size: SIMD2<Int>, format: MTLPixelFormat) throws {
        self.size = size
        first = try Self.texture(device, size, format, "SWFLayerFirst")
        second = try Self.texture(device, size, format, "SWFLayerSecond")
        blurred = try Self.texture(device, size, format, "SWFLayerBlurred")
        stencil = try Self.texture(device, size, .stencil8, "SWFLayerStencil")
    }

    var allocations: [any MTLAllocation] {
        [first, second, blurred, stencil]
    }

    func content(_ content: Content) -> any MTLTexture {
        content == .first ? first : second
    }

    func startPicture() {
        used = []
    }

    /// The first pass of a picture clears what the last picture left.
    func loadAction(for content: Content) -> MTLLoadAction {
        guard !used.contains(content) else { return .load }
        used.append(content)
        return .clear
    }

    /// Large enough for a layer over the whole view.
    static func largest(view: SIMD2<Float>) -> SIMD2<Int> {
        let room = SIMD2<Int>((view + 256).rounded(.up))
        return SIMD2(max(smallest, room.x), max(smallest, room.y))
    }

    private static func texture(
        _ device: any MTLDevice, _ size: SIMD2<Int>, _ format: MTLPixelFormat, _ label: String
    ) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: size.x, height: size.y, mipmapped: false
        )
        descriptor.usage = format == .stencil8 ? .renderTarget : [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw RendererError.textureAllocationFailed
        }
        texture.label = label
        return texture
    }
}

extension Renderer {
    /// The size of the layer textures, which are made here for the first layer and grow after
    /// a frame that had no room. Zero while no movie has a layer.
    func swfLayerSize(for movies: [SWFMovieResources], view: SIMD2<Float>) -> SIMD2<Int> {
        guard movies.contains(where: \.hasLayers) else { return .zero }
        let old = swf.layerTextures
        if let old, !old.isFull {
            return old.size
        }
        let smallest = SIMD2(repeating: SWFLayerTextures.smallest)
        let size = old == nil ? smallest : SWFLayerTextures.largest(view: view)
        if let old, old.size.x >= size.x, old.size.y >= size.y {
            old.isFull = false
            return old.size
        }
        guard
            let made = attempt({
                try SWFLayerTextures(
                    device: device, size: size, format: colorPixelFormat
                )
            })
        else { return old?.size ?? .zero }
        swf.layerTextures = made
        residencySet.addAllocations(made.allocations)
        residencySet.commit()
        retireAllocations(old?.allocations ?? [])
        return size
    }

    /// Writes the frame's data into its ring region, and draws its layers, the deepest first.
    func encodeSWFLayers(
        _ frame: SWFFrameBuilder, at place: SWFRingPlace, clears: Bool,
        stats: inout SWFDrawStats
    ) {
        let movie = frame.movie
        stats.skippedItems += frame.skipped + movie.buildSkipped
        uploadUIAtlasIfNeeded()
        guard let ring = place.ring(of: movie) else { return }
        writeSWFFrameData(frame: frame, movie: movie, slot: ring)
        guard
            let textures = swf.layerTextures, textures.size == frame.packer.size,
            let deepest = frame.layers.map(\.depth).max()
        else { return }
        if clears {
            textures.startPicture()
        }
        for depth in (0 ... deepest).reversed() {
            let layers = frame.layers.filter { $0.depth == depth }
            guard let content = layers.first?.content else { continue }
            let run = SWFLayerRun(data: SWFFrameData(frame: frame, ring: ring), layers: layers)
            encodeContent(of: run, content, textures: textures, stats: &stats)
            encodeBlurs(of: run, textures: textures)
        }
    }

    private func encodeContent(
        of run: SWFLayerRun, _ content: SWFLayerTextures.Content, textures: SWFLayerTextures,
        stats: inout SWFDrawStats
    ) {
        let descriptor = MTL4RenderPassDescriptor()
        descriptor.colorAttachments[0].texture = textures.content(content)
        descriptor.colorAttachments[0].loadAction = textures.loadAction(for: content)
        descriptor.colorAttachments[0].clearColor = MTLClearColor(
            red: 0, green: 0, blue: 0, alpha: 0
        )
        descriptor.colorAttachments[0].storeAction = .store
        descriptor.stencilAttachment.texture = textures.stencil
        descriptor.stencilAttachment.loadAction = .clear
        descriptor.stencilAttachment.clearStencil = 0
        descriptor.stencilAttachment.storeAction = .dontCare
        encodeSWFLayerPass(descriptor, label: "SWFLayerContent") { encoder in
            for layer in run.layers {
                encoder.setScissorRect(layer.scissor)
                encodeSWFOps(layer.ops, of: run.data, encoder: encoder, stats: &stats)
            }
        }
    }

    /// The first half of each blur.
    private func encodeBlurs(of run: SWFLayerRun, textures: SWFLayerTextures) {
        let blurred = run.layers.filter { $0.blur != nil }
        guard !blurred.isEmpty, let pipelines = swf.layerPipelines else { return }
        let descriptor = MTL4RenderPassDescriptor()
        descriptor.colorAttachments[0].texture = textures.blurred
        descriptor.colorAttachments[0].loadAction = .load
        descriptor.colorAttachments[0].storeAction = .store
        encodeSWFLayerPass(descriptor, label: "SWFLayerBlur") { encoder in
            encoder.setRenderPipelineState(pipelines.blur)
            encoder.setCullMode(.none)
            argumentTable.setSamplerState(
                uiResources.sampler.gpuResourceID, index: SamplerIndex.uiAtlas.rawValue
            )
            for layer in blurred {
                guard let blur = layer.blur else { continue }
                encoder.setScissorRect(layer.scissor)
                argumentTable.setTexture(
                    textures.content(layer.content).gpuResourceID,
                    index: TextureIndex.swfBitmap.rawValue
                )
                bindSWFData(of: blur, in: run.data)
                encoder.drawPrimitives(primitiveType: .triangle, vertexStart: 0, vertexCount: 6)
            }
        }
    }

    /// One offscreen pass that later passes may read.
    private func encodeSWFLayerPass(
        _ descriptor: MTL4RenderPassDescriptor, label: String,
        draw: (any MTL4RenderCommandEncoder) -> Void
    ) {
        guard let encoder = commandBuffer.makeRenderCommandEncoder(descriptor: descriptor) else {
            return
        }
        encoder.label = label
        encoder.setArgumentTable(argumentTable, stages: [.vertex, .fragment])
        draw(encoder)
        encoder.barrier(
            afterStages: .fragment, beforeQueueStages: .fragment, visibilityOptions: .device
        )
        encoder.endEncoding()
    }
}

/// The state of a movie that is drawn: one of several in this frame's slot.
struct SWFRingPlace {
    let subframe: Int
    let slot: Int

    /// The region of the movie's rings; nil when the movie has no room for the state.
    func ring(of movie: SWFMovieResources) -> Int? {
        subframe < movie.subframes ? slot * movie.subframes + subframe : nil
    }
}

/// A built frame and the ring region that holds its data.
struct SWFFrameData {
    let frame: SWFFrameBuilder
    let ring: Int
}

/// The layers of one frame that lie equally deep.
private struct SWFLayerRun {
    let data: SWFFrameData
    let layers: [SWFLayerDraw]
}

nonisolated extension SWFLayerDraw {
    var scissor: MTLScissorRect {
        MTLScissorRect(x: origin.x, y: origin.y, width: size.x, height: size.y)
    }
}
