// Static GPU objects for the SWF layer, built at init: content and mask pipelines,
// stencil states for clip layers, a repeat sampler, and 1x1 fallback textures. Per-movie
// resources live in RendererSWFMovie.swift.

public import Metal
public import MetalKit
public import OpenSkyFormatsSWF
public import OpenSkyRenderResources
import OpenSkyShaderTypes

/// Draw accounting for the most recently encoded SWF layer, mirrored to
/// `Renderer.lastSWFDrawStats` (house style: exact counts, written per frame).
nonisolated public struct SWFDrawStats: Equatable, Sendable {
    public var drawCalls = 0
    public var triangles = 0
    public var glyphs = 0
    /// Stencil-only clip draws (increments + decrements).
    public var maskDraws = 0
    /// Items that could not draw: unresolved fonts, missing characters,
    /// degenerate fill matrices, characters skipped by the scene flattener.
    public var skippedItems = 0

    public init(
        drawCalls: Int = 0,
        triangles: Int = 0,
        glyphs: Int = 0,
        maskDraws: Int = 0,
        skippedItems: Int = 0
    ) {
        self.drawCalls = drawCalls
        self.triangles = triangles
        self.glyphs = glyphs
        self.maskDraws = maskDraws
        self.skippedItems = skippedItems
    }
}

/// The SWF layer's long-lived state: static GPU objects plus the swappable
/// movie package. A class so renderer extensions can mutate movie/enable
/// state without adding stored properties to Renderer itself.
nonisolated public final class SWFPassResources {
    public let contentPipeline: any MTLRenderPipelineState
    public let maskPipeline: any MTLRenderPipelineState
    /// The two passes over a filtered layer; without them the layers draw nothing.
    var layerPipelines: SWFLayerPipelines?
    /// The pictures of the filtered layers; nil until a movie has one.
    var layerTextures: SWFLayerTextures?
    /// The frames built for this picture, in drawing order.
    var preparedFrames: [SWFFrameBuilder] = []
    /// The menu movie's place in `preparedFrames`; nil while none draws.
    var preparedMenuIndex: Int?
    /// The overlay movie's frame, drawn after the interface scene's model.
    var preparedOverlay: SWFFrameBuilder?
    var preparedStats = SWFDrawStats()
    /// Content draws: depth always/no write, stencil pass where the value
    /// equals the active-clip count (reference set per draw).
    public let contentDepthState: any MTLDepthStencilState
    /// Mask draws: stencil increment/decrement-clamp, color left untouched by
    /// the mask fragment's zero premultiplied output.
    public let maskIncrementState: any MTLDepthStencilState
    public let maskDecrementState: any MTLDepthStencilState
    public let repeatSampler: any MTLSamplerState
    /// 1x1 opaque white rgba8 — bound at TextureIndexSWFBitmap when a draw
    /// has no bitmap fill so the argument stays valid.
    public let whiteTexture: any MTLTexture
    /// 1x1 fallback ramp — bound at TextureIndexSWFGradient when the movie
    /// has no gradient fills.
    public let fallbackRamp: any MTLTexture

    /// A/B toggle mirrored by `Renderer.swfEnabled`.
    public var enabled = true
    /// Mirrored by `Renderer.swfHUDHidden`.
    public var hudHidden = false
    /// Centered scale multiplier over the fit-to-viewport mapping.
    var scale: Float = 1
    var opacity: Float = 1
    var textTranslator: ((String) -> String)?
    var soundPlayer: (@MainActor (String?) -> Void)?
    public var gamepadCount = 0
    public var movie: SWFMovieResources?
    /// The AS2 runtime driving `movie`, when one was started. nil keeps the
    /// layer on the static frame-1 path.
    public var runtime: SWFMovieRuntime?
    /// A second running movie drawn over `movie`.
    public var overlay: SWFOverlayLayer?
    /// The HUD movie, drawn under `movie`, so it stays on screen under a menu.
    public var hud: SWFOverlayLayer?
    public var lastDrawStats = SWFDrawStats()
    /// Bumped per setSWFMovie: namespaces glyph-atlas font keys so two loaded
    /// movies (or reloads) never collide in the shared atlas cache.
    public var generation = 0

    public init(
        contentPipeline: any MTLRenderPipelineState,
        maskPipeline: any MTLRenderPipelineState,
        contentDepthState: any MTLDepthStencilState,
        maskIncrementState: any MTLDepthStencilState,
        maskDecrementState: any MTLDepthStencilState,
        repeatSampler: any MTLSamplerState,
        whiteTexture: any MTLTexture,
        fallbackRamp: any MTLTexture
    ) {
        self.contentPipeline = contentPipeline
        self.maskPipeline = maskPipeline
        self.contentDepthState = contentDepthState
        self.maskIncrementState = maskIncrementState
        self.maskDecrementState = maskDecrementState
        self.repeatSampler = repeatSampler
        self.whiteTexture = whiteTexture
        self.fallbackRamp = fallbackRamp
    }
}

extension Renderer {
    /// 256-byte-aligned per-draw slot in the SWF uniform ring.
    nonisolated static let alignedSWFUniformsSize = (MemoryLayout<SWFDrawUniforms>
        .size + 0xFF) &
        -0x100

    public static func makeSWFPassResources(
        device: any MTLDevice,
        view: MTKView,
        library: any MTLLibrary,
        compiler: PipelineCache
    ) throws -> SWFPassResources {
        let resources = try SWFPassResources(
            contentPipeline: makeSWFPipeline(
                view: view, library: library, compiler: compiler,
                function: ("swfFragment", "SWFContent"), blendsInShader: true
            ),
            maskPipeline: makeSWFPipeline(
                view: view, library: library, compiler: compiler,
                function: ("swfMaskFragment", "SWFMask")
            ),
            contentDepthState: makeSWFContentDepthState(device: device),
            maskIncrementState: makeSWFMaskDepthState(device: device, increment: true),
            maskDecrementState: makeSWFMaskDepthState(device: device, increment: false),
            repeatSampler: makeSWFRepeatSampler(device: device),
            whiteTexture: makeSWFSolidTexture(
                device: device, pixel: [255, 255, 255, 255], label: "SWFWhiteFallback"
            ),
            fallbackRamp: makeSWFSolidTexture(
                device: device, pixel: [255, 255, 255, 255], label: "SWFRampFallback"
            )
        )
        resources.layerPipelines = try SWFLayerPipelines(
            blur: makeSWFPipeline(
                view: view, library: library, compiler: compiler,
                function: ("swfLayerBlurFragment", "SWFLayerBlur"), vertex: "swfLayerVertex",
                blendsInShader: true
            ),
            mix: makeSWFPipeline(
                view: view, library: library, compiler: compiler,
                function: ("swfLayerFragment", "SWFLayerMix"), vertex: "swfLayerVertex",
                blendsInShader: true
            )
        )
        return resources
    }

    private static func makeSWFPipeline(
        view: MTKView,
        library: any MTLLibrary,
        compiler: PipelineCache,
        function: (fragment: String, label: String),
        vertex: String = "swfVertex",
        blendsInShader: Bool = false
    ) throws -> any MTLRenderPipelineState {
        let (fragment, label) = function
        let vertexFunction = MTL4LibraryFunctionDescriptor()
        vertexFunction.library = library
        vertexFunction.name = vertex
        let fragmentFunction = MTL4LibraryFunctionDescriptor()
        fragmentFunction.library = library
        fragmentFunction.name = fragment
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = label
        descriptor.rasterSampleCount = view.sampleCount
        descriptor.vertexFunctionDescriptor = vertexFunction
        descriptor.fragmentFunctionDescriptor = fragmentFunction
        guard let color = descriptor.colorAttachments[0] else {
            throw RendererError.pipelineAttachmentMissing
        }
        color.pixelFormat = view.colorPixelFormat
        // The content fragments read the target and blend in gamma values
        // (docs/opensky/ui/swf-layer.md#the-shader). The mask fragment outputs zero,
        // which leaves the target untouched under the premultiplied over blend.
        guard !blendsInShader else {
            return try compiler.makeRenderPipelineState(descriptor: descriptor)
        }
        color.blendingState = .enabled
        color.sourceRGBBlendFactor = .one
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.rgbBlendOperation = .add
        color.sourceAlphaBlendFactor = .one
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        color.alphaBlendOperation = .add
        return try compiler.makeRenderPipelineState(descriptor: descriptor)
    }

    /// Content: draw over everything (depth always, no write); pass only
    /// where the stencil equals the active-clip count (reference per draw).
    private static func makeSWFContentDepthState(
        device: any MTLDevice
    ) throws -> any MTLDepthStencilState {
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.label = "SWFContentStencilEqual"
        descriptor.depthCompareFunction = .always
        descriptor.isDepthWriteEnabled = false
        let stencil = MTLStencilDescriptor()
        stencil.stencilCompareFunction = .equal
        stencil.stencilFailureOperation = .keep
        stencil.depthFailureOperation = .keep
        stencil.depthStencilPassOperation = .keep
        stencil.readMask = 0x3F
        stencil.writeMask = 0x00
        descriptor.frontFaceStencil = stencil
        descriptor.backFaceStencil = stencil
        guard let state = device.makeDepthStencilState(descriptor: descriptor) else {
            throw RendererError.depthStateAllocationFailed
        }
        return state
    }

    /// Masks: unconditional stencil increment (begin clip) or decrement (end
    /// clip) clamped at the range bounds, counting overlapping clip layers.
    private static func makeSWFMaskDepthState(
        device: any MTLDevice,
        increment: Bool
    ) throws -> any MTLDepthStencilState {
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.label = increment ? "SWFMaskIncrement" : "SWFMaskDecrement"
        descriptor.depthCompareFunction = .always
        descriptor.isDepthWriteEnabled = false
        let stencil = MTLStencilDescriptor()
        stencil.stencilCompareFunction = .always
        stencil.stencilFailureOperation = .keep
        stencil.depthFailureOperation = .keep
        stencil.depthStencilPassOperation = increment ? .incrementClamp : .decrementClamp
        stencil.readMask = 0x3F
        stencil.writeMask = 0x3F
        descriptor.frontFaceStencil = stencil
        descriptor.backFaceStencil = stencil
        guard let state = device.makeDepthStencilState(descriptor: descriptor) else {
            throw RendererError.depthStateAllocationFailed
        }
        return state
    }

    /// Linear repeat sampler for tiled bitmap fills (0x40/0x42).
    private static func makeSWFRepeatSampler(device: any MTLDevice) throws -> any MTLSamplerState {
        let descriptor = MTLSamplerDescriptor()
        descriptor.label = "SWFBitmapRepeat"
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        descriptor.sAddressMode = .repeat
        descriptor.tAddressMode = .repeat
        descriptor.supportArgumentBuffers = true
        guard let sampler = device.makeSamplerState(descriptor: descriptor) else {
            throw RendererError.samplerAllocationFailed
        }
        return sampler
    }

    private static func makeSWFSolidTexture(
        device: any MTLDevice,
        pixel: [UInt8],
        label: String
    ) throws -> any MTLTexture {
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false
        )
        descriptor.usage = .shaderRead
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw RendererError.textureAllocationFailed
        }
        texture.label = label
        pixel.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            unsafe texture.replace(
                region: MTLRegionMake2D(0, 0, 1, 1),
                mipmapLevel: 0,
                withBytes: base,
                bytesPerRow: 4
            )
        }
        return texture
    }
}
