// The MetalFX temporal upscaler's pipelines and targets. The scene renders into the
// input targets at the render scale; the scaler writes the output at the display size.
// See docs/rendering/upscaling.md.

public import Metal
public import MetalFX
import MetalKit
public import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes

/// The motion and composite pipelines, built once with the renderer.
final class UpscaleResources {
    let cameraMotion: any MTLRenderPipelineState
    let staticMotion: any MTLRenderPipelineState
    let skinnedMotion: any MTLRenderPipelineState
    let composite: any MTLRenderPipelineState
    /// Wind-moved trees and grass, drawn again with last frame's wind.
    let treeMotion: any MTLRenderPipelineState
    let treeMotionAlphaTested: any MTLRenderPipelineState
    let grassMotion: any MTLRenderPipelineState
    /// The reactive mask's draws and the thin-feature hold.
    let masks: UpscaleMaskPipelines
    /// Passes only where a moving surface is the visible one; writes no depth.
    let motionDepthState: any MTLDepthStencilState
    let uniformBuffer: any MTLBuffer
    /// Nil when the GPU has no Metal 4 temporal scaler.
    let temporalUnavailableReason: String?
    let spatialUnavailableReason: String?
    let interpolatorUnavailableReason: String?

    nonisolated static let motionFormat = MTLPixelFormat.rg16Float
    nonisolated static let outputFormat = MTLPixelFormat.rgba16Float
    nonisolated static let reactiveFormat = MTLPixelFormat.r8Unorm
    static let uniformStride = (MemoryLayout<UpscaleMotionUniforms>.size + 0xFF) & -0x100

    init(view: MTKView, library: any MTLLibrary, compiler: PipelineCache) throws {
        let device = compiler.device
        func make(
            _ recipe: (vertex: String, fragment: String),
            layout: MTLVertexDescriptor? = nil,
            format: MTLPixelFormat
        ) throws -> any MTLRenderPipelineState {
            try Self.pipeline(
                recipe,
                layout: layout,
                format: (format, false),
                source: (library, compiler)
            )
        }
        cameraMotion = try make(
            ("textureReadbackVertex", "cameraMotionFragment"), format: Self.motionFormat
        )
        staticMotion = try make(
            ("staticMotionVertex", "objectMotionFragment"),
            layout: StaticVertexLayout.vertexDescriptor(),
            format: Self.motionFormat
        )
        skinnedMotion = try make(
            ("skinnedMotionVertex", "objectMotionFragment"),
            layout: SkinVertexLayout.vertexDescriptor(),
            format: Self.motionFormat
        )
        composite = try make(
            ("textureReadbackVertex", "upscaleCompositeFragment"),
            format: view.colorPixelFormat
        )
        treeMotion = try make(
            ("treeMotionVertex", "windMotionFragment"),
            layout: StaticVertexLayout.vertexDescriptor(), format: Self.motionFormat
        )
        treeMotionAlphaTested = try make(
            ("treeMotionVertex", "windMotionAlphaFragment"),
            layout: StaticVertexLayout.vertexDescriptor(), format: Self.motionFormat
        )
        grassMotion = try make(
            ("grassMotionVertex", "windMotionAlphaFragment"),
            layout: StaticVertexLayout.vertexDescriptor(), format: Self.motionFormat
        )
        masks = try UpscaleMaskPipelines(library: library, compiler: compiler)
        let depth = MTLDepthStencilDescriptor()
        depth.label = "MotionDepth"
        depth.depthCompareFunction = .lessEqual
        depth.isDepthWriteEnabled = false
        guard let depthState = device.makeDepthStencilState(descriptor: depth) else {
            throw RendererError.depthStateAllocationFailed
        }
        motionDepthState = depthState
        uniformBuffer = try GPUFactory.makeUniformBuffer(
            device: device, length: Self.uniformStride * GPUFactory.maxFramesInFlight,
            label: "UpscaleMotionUniforms"
        )
        temporalUnavailableReason = MTLFXTemporalScalerDescriptor.supportsMetal4FX(device)
            ? nil : "This GPU has no MetalFX temporal scaler"
        spatialUnavailableReason = MTLFXSpatialScalerDescriptor.supportsMetal4FX(device)
            ? nil : "This GPU has no MetalFX spatial scaler"
        interpolatorUnavailableReason = FrameInterpolationSupport.unsupportedReason(device)
    }

    static func pipeline(
        _ recipe: (vertex: String, fragment: String),
        layout: MTLVertexDescriptor?,
        format: (pixels: MTLPixelFormat, keepsLargest: Bool),
        source: (library: any MTLLibrary, compiler: PipelineCache)
    ) throws -> any MTLRenderPipelineState {
        let vertex = MTL4LibraryFunctionDescriptor()
        vertex.library = source.library
        vertex.name = recipe.vertex
        let fragment = MTL4LibraryFunctionDescriptor()
        fragment.library = source.library
        fragment.name = recipe.fragment
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = recipe.fragment
        descriptor.vertexFunctionDescriptor = vertex
        descriptor.fragmentFunctionDescriptor = fragment
        descriptor.vertexDescriptor = layout
        descriptor.colorAttachments[0].pixelFormat = format.pixels
        if format.keepsLargest, let color = descriptor.colorAttachments[0] {
            color.blendingState = .enabled
            color.rgbBlendOperation = .max
            color.alphaBlendOperation = .max
        }
        return try source.compiler.makeRenderPipelineState(descriptor: descriptor)
    }
}

/// One of the two MetalFX scalers.
nonisolated enum UpscaleScaler {
    case temporal(any MTL4FXTemporalScaler)
    case spatial(any MTL4FXSpatialScaler)
}

/// The sizes and formats one scaler build needs, as values that cross to the build task.
nonisolated struct UpscaleScalerRequest: Equatable, Sendable {
    let kind: UpscalerKind
    let input: SIMD2<Int>
    let output: SIMD2<Int>
    let colorFormat: MTLPixelFormat
    let interpolates: Bool
}

/// The input and output targets of one input and output size, and their scaler.
final class UpscaleTargets {
    let color: any MTLTexture
    let depth: any MTLTexture
    /// Only the temporal scaler reads motion and the reactive mask.
    let motion: any MTLTexture?
    let reactive: (any MTLTexture)?
    /// The thin-feature hold's result and last frame's, at the output size; they swap each
    /// frame. Only the temporal scaler has them.
    private(set) var held: [any MTLTexture]
    /// A stencil view of the scene depth, for the hold's held-out bit. The scene may draw
    /// into another depth target than `depth`, so the view follows the one it used.
    private var stencilView: (depth: ObjectIdentifier, view: any MTLTexture)?
    /// The scaler writes here; with interpolation it swaps with `interpolation.history`.
    private(set) var output: any MTLTexture
    let scaler: UpscaleScaler
    let interpolation: InterpolationTargets?
    /// What was asked for, with `interpolates` false when MetalFX refused the interpolator.
    let request: UpscaleScalerRequest

    var kind: UpscalerKind {
        if case .spatial = scaler {
            return .spatial
        }
        return .temporal
    }

    var inputSize: SIMD2<Int> {
        SIMD2(color.width, color.height)
    }

    var outputSize: SIMD2<Int> {
        SIMD2(output.width, output.height)
    }

    var allocations: [any MTLAllocation] {
        [color, depth, motion, reactive, output]
            .compactMap(\.self) + held + (interpolation?.allocations ?? [])
    }

    /// The stencil of `sceneDepth`, as a texture the hold can read.
    func stencil(of sceneDepth: any MTLTexture) -> (any MTLTexture)? {
        let key = ObjectIdentifier(sceneDepth)
        if let stencilView, stencilView.depth == key {
            return stencilView.view
        }
        let view = sceneDepth.makeTextureView(pixelFormat: .x32_stencil8)
        stencilView = view.map { (key, $0) }
        return view
    }

    /// Makes this frame's hold result last frame's, so the next frame writes the other.
    func swapHeld() {
        held.swapAt(0, 1)
    }

    /// Keeps this frame's scaler output as the interpolator's previous frame.
    func swapInterpolationHistory() {
        guard let interpolation else { return }
        (output, interpolation.history) = (interpolation.history, output)
        interpolation.historyValid = true
    }

    init(
        _ request: UpscaleScalerRequest,
        scaler: UpscaleScaler,
        interpolator: (any MTL4FXFrameInterpolator)?,
        device: any MTLDevice
    ) throws {
        let (input, outputSize, colorFormat) = (request.input, request.output, request.colorFormat)
        let usage: (color: MTLTextureUsage, output: MTLTextureUsage)
        var readUsage = MTLTextureUsage.shaderRead
        var reactiveUsage: MTLTextureUsage?
        switch scaler {
        case let .temporal(temporal):
            usage = (temporal.colorTextureUsage, temporal.outputTextureUsage)
            reactiveUsage = temporal.reactiveTextureUsage
            readUsage = temporal.depthTextureUsage.union(temporal.motionTextureUsage)
            if let interpolator {
                readUsage.formUnion(
                    interpolator.depthTextureUsage.union(interpolator.motionTextureUsage)
                )
                // Metal 4 tracks no hazards: the interpolator reads the scaler's output.
                let fence = device.makeFence()
                temporal.fence = fence
                interpolator.fence = fence
            }
        case let .spatial(spatial):
            usage = (spatial.colorTextureUsage, spatial.outputTextureUsage)
        }
        self.scaler = scaler
        self.request = UpscaleScalerRequest(
            kind: request.kind, input: input, output: outputSize, colorFormat: colorFormat,
            interpolates: interpolator != nil
        )
        let kind = request.kind
        func texture(
            _ format: MTLPixelFormat, _ size: SIMD2<Int>, _ usage: MTLTextureUsage, _ label: String
        ) throws -> any MTLTexture {
            try Self.privateTexture(
                device: device, shape: (format, size), usage: usage, label: label
            )
        }
        color = try texture(colorFormat, input, [.renderTarget, usage.color], "UpscaleInputColor")
        depth = try texture(
            .depth32Float_stencil8, input, [.renderTarget, readUsage], "UpscaleInputDepth"
        )
        motion = kind == .temporal
            ? try texture(
                UpscaleResources.motionFormat, input, [.renderTarget, readUsage], "UpscaleMotion"
            )
            : nil
        (reactive, held) = try Self.maskTargets(
            reactiveUsage, sizes: (input, outputSize), device: device
        )
        let outputFormat = kind == .spatial ? colorFormat : UpscaleResources.outputFormat
        let outputUsage = usage.output.union(.shaderRead)
            .union(interpolator?.colorTextureUsage ?? [])
        output = try texture(outputFormat, outputSize, outputUsage, "UpscaleOutput")
        interpolation = try interpolator.map { interpolator in
            try InterpolationTargets(
                interpolator: interpolator,
                history: texture(outputFormat, outputSize, outputUsage, "UpscaleOutputHistory"),
                frame: texture(
                    outputFormat, outputSize, interpolator.outputTextureUsage.union(.shaderRead),
                    "InterpolatedFrame"
                )
            )
        }
    }

    /// The reactive mask at the input size and the hold's two results at the output size;
    /// none without a reactive usage, which only the temporal scaler gives.
    private static func maskTargets(
        _ reactiveUsage: MTLTextureUsage?, sizes: (input: SIMD2<Int>, output: SIMD2<Int>),
        device: any MTLDevice
    ) throws -> (reactive: (any MTLTexture)?, held: [any MTLTexture]) {
        guard let reactiveUsage else { return (nil, []) }
        let reactive = try privateTexture(
            device: device, shape: (UpscaleResources.reactiveFormat, sizes.input),
            usage: [.renderTarget, reactiveUsage], label: "UpscaleReactive"
        )
        let held = try ["UpscaleHeldA", "UpscaleHeldB"].map {
            try privateTexture(
                device: device, shape: (UpscaleResources.outputFormat, sizes.output),
                usage: [.shaderRead, .shaderWrite], label: $0
            )
        }
        return (reactive, held)
    }

    static func privateTexture(
        device: any MTLDevice, shape: (format: MTLPixelFormat, size: SIMD2<Int>),
        usage: MTLTextureUsage, label: String
    ) throws -> any MTLTexture {
        let (format, size) = shape
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: size.x, height: size.y, mipmapped: false
        )
        descriptor.usage = usage
        descriptor.storageMode = .private
        guard let texture = device.makeTexture(descriptor: descriptor) else {
            throw RendererError.upscalerUnavailable
        }
        texture.label = label
        return texture
    }
}
