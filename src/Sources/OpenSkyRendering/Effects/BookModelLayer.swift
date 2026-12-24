// The 3D book of the book menu: a skinned model drawn in front of the paused world, its
// own lights, and four page targets the book movie is drawn into, one page a frame.
// See docs/skyrim/ui/books.md#the-3d-book.

@preconcurrency @unsafe public import Metal
import MetalKit
import OpenSkyRenderCore
import OpenSkyRenderResources
public import simd

/// The four square page targets of one open book and the paper drawn under the text.
public final class BookPageTargets {
    public static let count = 4
    /// Target `i` is the colour texture of the page node `Base Page<i+1>`.
    public let pages: [any MTLTexture]
    let depthStencil: any MTLTexture
    /// The blank paper, the texture already on `Base Page1`; nil leaves the page white.
    public let paper: (any MTLTexture)?
    /// Where the movie stage is drawn, in 0 to 1 of the target: x, y, width, height.
    public let textRect: SIMD4<Float>

    public init(
        pages: [any MTLTexture], depthStencil: any MTLTexture, paper: (any MTLTexture)?,
        textRect: SIMD4<Float>
    ) {
        self.pages = pages
        self.depthStencil = depthStencil
        self.paper = paper
        self.textRect = textRect
    }

    var allocations: [any MTLAllocation] {
        pages + [depthStencil] + (paper.map { [$0] } ?? [])
    }

    /// The text rectangle from the `PageText` UV range, clamped to the target. Nil, or an
    /// empty range, gives the whole target.
    nonisolated public static func textRect(
        uvMin: SIMD2<Float>?,
        uvMax: SIMD2<Float>?
    ) -> SIMD4<Float> {
        guard let uvMin, let uvMax else { return SIMD4(0, 0, 1, 1) }
        let low = simd_clamp(simd_min(uvMin, uvMax), .zero, SIMD2(repeating: 1))
        let high = simd_clamp(simd_max(uvMin, uvMax), .zero, SIMD2(repeating: 1))
        let size = high - low
        guard size.x > 0, size.y > 0 else { return SIMD4(0, 0, 1, 1) }
        return SIMD4(low.x, low.y, size.x, size.y)
    }
}

/// The book scene's own camera. The book draws in its own coordinates, never the world's.
nonisolated public struct BookModelCamera: Equatable, Sendable {
    public var viewProjection: float4x4
    public var eye: SIMD3<Float>
    public var forward: SIMD3<Float>
    public var right: SIMD3<Float>
    public var up: SIMD3<Float>

    public init(
        viewProjection: float4x4, eye: SIMD3<Float>, forward: SIMD3<Float>,
        right: SIMD3<Float>, up: SIMD3<Float>
    ) {
        self.viewProjection = viewProjection
        self.eye = eye
        self.forward = forward
        self.right = right
        self.up = up
    }
}

/// The renderer's book state: the rig, its page targets, its lights, and the page the
/// next frame draws.
public final class BookModelLayer {
    var rig: (any RenderRig)?
    var pages: BookPageTargets?
    /// The book's own lights. Only the book's draws take them.
    var lights: [RenderPointLight] = []
    var camera: BookModelCamera?
    /// The menu movie draws over the model instead of under it.
    var isUnderMenu = false
    /// True while the book's draws encode, so they take the book's lights only.
    var isDrawing = false
    /// The frame uniforms of the book's draws, one slot per frame in flight.
    let uniformBuffer: any MTLBuffer
    /// Whether the menu movie draws into the pages instead of the screen. Off once the
    /// menu closes, while the book still moves away.
    var takesMenuMovie = false
    /// The movie as each page target shows it, built this frame and encoded before the
    /// scene pass; a page not in it keeps what it drew last.
    var pendingPages: [Int: SWFFrameBuilder] = [:]
    /// The page the last frame drew, for the readout.
    public internal(set) var lastPageDrawn: Int?
    /// The drawable's height in pixels, the side of a page target.
    var screenHeight = 1080
    let paperPipeline: any MTLRenderPipelineState
    let paperDepthState: any MTLDepthStencilState

    init(library: any MTLLibrary, view: MTKView, compiler: PipelineCache) throws {
        let vertex = MTL4LibraryFunctionDescriptor()
        vertex.library = library
        vertex.name = "bookPaperVertex"
        let fragment = MTL4LibraryFunctionDescriptor()
        fragment.library = library
        fragment.name = "bookPaperFragment"
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = "BookPaper"
        descriptor.rasterSampleCount = view.sampleCount
        descriptor.vertexFunctionDescriptor = vertex
        descriptor.fragmentFunctionDescriptor = fragment
        guard let color = descriptor.colorAttachments[0] else {
            throw RendererError.pipelineAttachmentMissing
        }
        color.pixelFormat = view.colorPixelFormat
        paperPipeline = try compiler.makeRenderPipelineState(descriptor: descriptor)
        let depth = MTLDepthStencilDescriptor()
        depth.label = "BookPaperDepth"
        depth.depthCompareFunction = .always
        depth.isDepthWriteEnabled = false
        guard let state = compiler.device.makeDepthStencilState(descriptor: depth) else {
            throw RendererError.depthStateAllocationFailed
        }
        paperDepthState = state
        guard
            let buffer = compiler.device.makeBuffer(
                length: Renderer.alignedFrameUniformsSize * GPUFactory.maxFramesInFlight,
                options: .storageModeShared
            )
        else {
            throw RendererError.bufferAllocationFailed
        }
        buffer.label = "BookFrameUniforms"
        uniformBuffer = buffer
    }

    var allocations: [any MTLAllocation] {
        (rig?.render.residencyAllocations ?? []) + (pages?.allocations ?? [])
    }
}
