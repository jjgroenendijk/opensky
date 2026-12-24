// Renderer setup factories: pipelines, depth state, sampler, uniform buffers, residency
// set. Static, with the device passed in (docs/opensky/rendering/metal4-renderer.md).

public import Metal
public import MetalKit
public import OpenSkyRenderCore
public import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

// MARK: - Setup factories

/// Skinned shapes with a blending alpha property, such as beards and brows.
nonisolated public struct SkinnedBlendedPipelines: Sendable {
    public let skinned: any MTLRenderPipelineState
    public let morphed: any MTLRenderPipelineState
}

/// Shapes whose blend adds light, such as glow cards, by mesh kind.
nonisolated public struct AdditivePipelines: Sendable {
    let staticMesh: any MTLRenderPipelineState
    let skinned: any MTLRenderPipelineState
    let morphed: any MTLRenderPipelineState
}

/// The scene pass's pipeline states, built together from one library.
nonisolated public struct RenderPipelines: Sendable {
    public let sky: any MTLRenderPipelineState
    /// The cloud layers and the sky objects drawn over the gradient.
    public let skyLayers: SkyLayerPipelines
    public let opaque: any MTLRenderPipelineState
    public let alphaTest: any MTLRenderPipelineState
    /// Shapes with a blending alpha property, drawn after water.
    public let blended: any MTLRenderPipelineState
    public let skinnedBlended: SkinnedBlendedPipelines
    public let additive: AdditivePipelines
    public let skinnedOpaque: any MTLRenderPipelineState
    public let skinnedAlphaTest: any MTLRenderPipelineState
    public let morphedSkinnedOpaque: any MTLRenderPipelineState
    public let morphedSkinnedAlphaTest: any MTLRenderPipelineState
    public let solid: SolidPipelines
    public let grass: any MTLRenderPipelineState
    public let terrain: any MTLRenderPipelineState
    public let water: any MTLRenderPipelineState
    public let particles: ParticlePipelines
    /// Ribbon bands: strips, rain streaks, and lightning.
    public let ribbons: ParticlePipelines
    /// Render-debug twins of the five geometry paths, built up front so a mode change
    /// binds a state instead of compiling one.
    public let debug: DebugRenderPipelines
}

nonisolated public struct ParticlePipelines: Sendable {
    let alpha: any MTLRenderPipelineState
    let additive: any MTLRenderPipelineState
    let additiveOne: any MTLRenderPipelineState
    let multiply: any MTLRenderPipelineState

    func pipeline(for mode: ParticleBlendMode) -> any MTLRenderPipelineState {
        switch mode {
        case .alpha: alpha
        case .additive: additive
        case .additiveOne: additiveOne
        case .multiply: multiply
        }
    }
}

/// Sun-shadow depth pipelines, no color attachment. `alphaTest` discards; `skinned`
/// covers opaque and alpha-tested skinned casters, which cast a solid shadow.
nonisolated public struct ShadowPipelines: Sendable {
    let staticCaster: any MTLRenderPipelineState
    let alphaTest: any MTLRenderPipelineState
    let skinned: any MTLRenderPipelineState
    let morphedSkinned: any MTLRenderPipelineState
    /// Skinned cutouts, such as hair and fur cards: sample the texture and discard.
    let skinnedAlphaTest: any MTLRenderPipelineState
    let morphedSkinnedAlphaTest: any MTLRenderPipelineState
    let terrain: any MTLRenderPipelineState
}

/// Every long-lived sun-shadow GPU object, built + stored as a unit so the
/// renderer init/state stays compact.
nonisolated public struct ShadowResources {
    public let pipelines: ShadowPipelines
    /// The same casters, mapped to a shadow light's paraboloid view.
    let paraboloidPipelines: ShadowPipelines
    public let sampler: any MTLSamplerState
    /// Replaced when the player picks another shadow map resolution.
    public internal(set) var map: any MTLTexture
}

extension Renderer {
    nonisolated public static var nearPlane: Float {
        10
    }

    /// Past the 250,000-unit distant LOD reach plus half a level-32 block's diagonal, so
    /// the farthest block is not clipped. Depth precision depends on the near plane.
    nonisolated public static var farPlane: Float {
        350_000
    }

    nonisolated public static var worldClipPlanes: CameraClipPlanes {
        CameraClipPlanes(near: nearPlane, far: farPlane)
    }

    /// Sun-shadow far bound (high quality): 3 exterior cells (4096 units each),
    /// matching the resident streaming grid. Casters beyond it are un-shadowed
    /// by design.
    nonisolated public static var shadowDistance: Float {
        12288
    }

    /// Low-quality sun-shadow far bound: 2 exterior cells. Shorter range +
    /// fewer cascades (see shadowCascadeCount) trade shadow reach for cost.
    nonisolated static var shadowDistanceLow: Float {
        8192
    }

    /// Light near plane extended backwards (toward the sun) by this many world
    /// units so casters between the sun and a cascade slice still render.
    nonisolated static var shadowCasterBackup: Float {
        12288
    }

    /// Blend between uniform + logarithmic cascade splits (0 = uniform).
    nonisolated static var shadowSplitLambda: Float {
        0.7
    }

    /// Raster depth bias for the shadow pre-pass: constant + slope-scaled,
    /// no clamp. Trades a little peter-panning for acne removal; tune against
    /// the real install if either shows.
    nonisolated static var shadowDepthBias: Float {
        2
    }

    nonisolated static var shadowSlopeScale: Float {
        3
    }

    static func makeEndFrameEvent(device: any MTLDevice) throws -> any MTLSharedEvent {
        guard let event = device.makeSharedEvent() else {
            throw RendererError.sharedEventUnavailable
        }
        return event
    }

    public static func makeCommandAllocators(device: any MTLDevice) throws
        -> [any MTL4CommandAllocator]
    {
        try (0 ..< GPUFactory.maxFramesInFlight).map { _ in
            guard let allocator = device.makeCommandAllocator() else {
                throw RendererError.commandAllocatorUnavailable
            }
            return allocator
        }
    }

    /// The image-space composite pass and the effect layer.
    static func makeEffectResources(
        view: MTKView, library: any MTLLibrary, compiler: PipelineCache
    ) throws -> ((ImageSpacePassResources, EffectLayer), (GPUCullState, UpscaleState)) {
        let device = compiler.device
        return try (
            (
                ImageSpacePassResources(
                    device: device, library: library, compiler: compiler,
                    pixelFormat: view.colorPixelFormat
                ),
                EffectLayer(device: device, library: library, view: view, compiler: compiler)
            ),
            (
                GPUCullState(resources: GPUCullingResources(library: library, compiler: compiler)),
                UpscaleState(
                    resources: UpscaleResources(view: view, library: library, compiler: compiler)
                )
            )
        )
    }

    /// Long-lived resources for passes outside the base scene pipelines.
    /// Grouping their factories keeps Renderer.init below the strict body cap.
    public static func makeAuxiliaryResources(
        view: MTKView,
        library: any MTLLibrary,
        compiler: PipelineCache
    ) throws -> (
        shadowAndUI: (ShadowResources, UIResources),
        overlayAndSWF: (WorldOverlayResources, SWFPassResources)
    ) {
        let device = compiler.device
        return try (
            (
                makeShadowResources(device: device, library: library, compiler: compiler),
                makeUIResources(
                    device: device, view: view, library: library, compiler: compiler
                )
            ),
            (
                makeWorldOverlayResources(
                    device: device, view: view, library: library, compiler: compiler
                ),
                makeSWFPassResources(
                    device: device, view: view, library: library, compiler: compiler
                )
            )
        )
    }

    /// Argument table sized for the whole scene pass. Buffers: vertices,
    /// frame + draw uniforms, terrain weights, instance transforms, particles.
    /// Textures: base diffuse + the terrain layer array.
    public static func makeArgumentTable(device: any MTLDevice) throws -> any MTL4ArgumentTable {
        let descriptor = MTL4ArgumentTableDescriptor()
        // Highest buffer index is the bone pivots.
        descriptor.maxBufferBindCount = BufferIndex.bonePivots.rawValue + 1
        // The membrane holes textures are the highest slots.
        descriptor.maxTextureBindCount = TextureIndex.membraneHoles.rawValue
            + MembraneHolesFrame.slotCount
        // Trilinear + shadow-compare + UI clamp + SWF repeat.
        descriptor.maxSamplerStateBindCount = 4
        return try device.makeArgumentTable(descriptor: descriptor)
    }

    /// Per-frame uniform ring: one aligned slot per in-flight frame.
    /// The frame uniforms and the cube bound where a material has no cube map.
    static func makeFrameResources(device: any MTLDevice) throws
        -> (any MTLBuffer, any MTLTexture)
    {
        try (
            makeFrameUniformBuffer(device: device),
            TextureLoader.makePlaceholder(device: device, usage: .cube)
        )
    }

    static func makeFrameUniformBuffer(device: any MTLDevice) throws -> any MTLBuffer {
        try GPUFactory.makeUniformBuffer(
            device: device,
            length: alignedFrameUniformsSize * GPUFactory.maxFramesInFlight,
            label: "FrameUniforms"
        )
    }

    public static func makePipelines(
        view: MTKView,
        library: any MTLLibrary,
        compiler: PipelineCache
    ) throws -> RenderPipelines {
        func makeVariant(
            alphaTest: Bool,
            skinned: Bool = false,
            morphed: Bool = false
        ) throws -> any MTLRenderPipelineState {
            try makeMeshPipeline(
                MeshPipelineVariant(alphaTest: alphaTest, skinned: skinned, morphed: morphed),
                library: library, compiler: compiler, view: view
            )
        }
        return try RenderPipelines(
            sky: makeSkyPipeline(library: library, compiler: compiler, view: view),
            skyLayers: SkyLayerPipelines(
                clouds: makeCloudPipeline(library: library, compiler: compiler, view: view),
                objects: makeSkyObjectPipelines(library: library, compiler: compiler, view: view)
            ),
            opaque: makeVariant(alphaTest: false),
            alphaTest: makeVariant(alphaTest: true),
            blended: makeMeshPipeline(
                MeshPipelineVariant(alphaTest: true, blended: true),
                library: library, compiler: compiler, view: view
            ),
            skinnedBlended: SkinnedBlendedPipelines(
                skinned: makeMeshPipeline(
                    MeshPipelineVariant(alphaTest: true, skinned: true, blended: true),
                    library: library, compiler: compiler, view: view
                ),
                morphed: makeMeshPipeline(
                    MeshPipelineVariant(
                        alphaTest: true,
                        skinned: true,
                        morphed: true,
                        blended: true
                    ),
                    library: library, compiler: compiler, view: view
                )
            ),
            additive: makeAdditivePipelines(library: library, compiler: compiler, view: view),
            skinnedOpaque: makeVariant(alphaTest: false, skinned: true),
            skinnedAlphaTest: makeVariant(alphaTest: true, skinned: true),
            morphedSkinnedOpaque: makeVariant(
                alphaTest: false, skinned: true, morphed: true
            ),
            morphedSkinnedAlphaTest: makeVariant(
                alphaTest: true, skinned: true, morphed: true
            ),
            solid: SolidPipelines(library: library, compiler: compiler, view: view),
            grass: makeGrassPipeline(library: library, compiler: compiler, view: view),
            terrain: makeTerrainPipeline(library: library, compiler: compiler, view: view),
            water: makeWaterPipeline(library: library, compiler: compiler, view: view),
            particles: makeParticlePipelines(
                library: library, compiler: compiler, view: view
            ),
            ribbons: makeRibbonPipelines(library: library, compiler: compiler, view: view),
            debug: makeDebugPipelines(library: library, compiler: compiler, view: view)
        )
    }

    private static func makeAdditivePipelines(
        library: any MTLLibrary,
        compiler: PipelineCache,
        view: MTKView
    ) throws -> AdditivePipelines {
        func make(skinned: Bool, morphed: Bool) throws -> any MTLRenderPipelineState {
            var variant = MeshPipelineVariant(
                alphaTest: true, skinned: skinned, morphed: morphed, blended: true
            )
            variant.additive = true
            return try makeMeshPipeline(variant, library: library, compiler: compiler, view: view)
        }
        return try AdditivePipelines(
            staticMesh: make(skinned: false, morphed: false),
            skinned: make(skinned: true, morphed: false),
            morphed: make(skinned: true, morphed: true)
        )
    }

    private static func makeRibbonPipelines(
        library: any MTLLibrary,
        compiler: PipelineCache,
        view: MTKView
    ) throws -> ParticlePipelines {
        try makeBlendPipelines(
            BlendPipelineNames(
                vertex: "ribbonVertex", fragment: "particleFragment", label: "Ribbons"
            ),
            library: library, compiler: compiler, view: view
        )
    }

    private static func makeParticlePipelines(
        library: any MTLLibrary,
        compiler: PipelineCache,
        view: MTKView
    ) throws -> ParticlePipelines {
        try makeBlendPipelines(
            BlendPipelineNames(
                vertex: "particleVertex", fragment: "particleFragment", label: "Particles"
            ),
            library: library, compiler: compiler, view: view
        )
    }

    /// The shader pair and label of a set of blend pipelines.
    struct BlendPipelineNames {
        let vertex: String
        let fragment: String
        let label: String
    }

    /// One pipeline per blend mode for a vertex and fragment function pair.
    static func makeBlendPipelines(
        _ names: BlendPipelineNames,
        library: any MTLLibrary,
        compiler: PipelineCache,
        view: MTKView
    ) throws -> ParticlePipelines {
        func make(_ mode: ParticleBlendMode) throws -> any MTLRenderPipelineState {
            try makeParticlePipeline(
                library: library, compiler: compiler, view: view, blend: (mode, names)
            )
        }
        return try ParticlePipelines(
            alpha: make(.alpha), additive: make(.additive), additiveOne: make(.additiveOne),
            multiply: make(.multiply)
        )
    }

    private static func makeSkyPipeline(
        library: any MTLLibrary,
        compiler: PipelineCache,
        view: MTKView
    ) throws -> any MTLRenderPipelineState {
        let vertexFunction = MTL4LibraryFunctionDescriptor()
        vertexFunction.library = library
        vertexFunction.name = "skyVertex"
        let fragmentFunction = MTL4LibraryFunctionDescriptor()
        fragmentFunction.library = library
        fragmentFunction.name = "skyFragment"
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = "ProceduralSky"
        descriptor.rasterSampleCount = view.sampleCount
        descriptor.vertexFunctionDescriptor = vertexFunction
        descriptor.fragmentFunctionDescriptor = fragmentFunction
        descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
        return try compiler.makeRenderPipelineState(descriptor: descriptor)
    }

    private static func makeCloudPipeline(
        library: any MTLLibrary,
        compiler: PipelineCache,
        view: MTKView
    ) throws -> any MTLRenderPipelineState {
        let vertexFunction = MTL4LibraryFunctionDescriptor()
        vertexFunction.library = library
        vertexFunction.name = "cloudVertex"
        let fragmentFunction = MTL4LibraryFunctionDescriptor()
        fragmentFunction.library = library
        fragmentFunction.name = "cloudFragment"
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = "WeatherClouds"
        descriptor.rasterSampleCount = view.sampleCount
        descriptor.vertexFunctionDescriptor = vertexFunction
        descriptor.fragmentFunctionDescriptor = fragmentFunction
        guard let color = descriptor.colorAttachments[0] else {
            throw RendererError.pipelineAttachmentMissing
        }
        color.pixelFormat = view.colorPixelFormat
        color.blendingState = .enabled
        color.sourceRGBBlendFactor = .sourceAlpha
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.sourceAlphaBlendFactor = .one
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        return try compiler.makeRenderPipelineState(descriptor: descriptor)
    }

    private static func makeWaterPipeline(
        library: any MTLLibrary,
        compiler: PipelineCache,
        view: MTKView
    ) throws -> any MTLRenderPipelineState {
        let vertexFunction = MTL4LibraryFunctionDescriptor()
        vertexFunction.library = library
        vertexFunction.name = "waterVertex"
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = "CellWaterBlend"
        descriptor.rasterSampleCount = view.sampleCount
        descriptor.vertexFunctionDescriptor = vertexFunction
        descriptor.fragmentFunctionDescriptor = specializedFragment(
            "waterFragment", library: library, debugView: false
        )
        descriptor.vertexDescriptor = StaticVertexLayout.vertexDescriptor()
        guard let color = descriptor.colorAttachments[0] else {
            throw RendererError.pipelineAttachmentMissing
        }
        color.pixelFormat = view.colorPixelFormat
        color.blendingState = .enabled
        color.sourceRGBBlendFactor = .sourceAlpha
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.rgbBlendOperation = .add
        color.sourceAlphaBlendFactor = .one
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        color.alphaBlendOperation = .add
        return try compiler.makeRenderPipelineState(descriptor: descriptor)
    }

    private static func makeParticlePipeline(
        library: any MTLLibrary,
        compiler: PipelineCache,
        view: MTKView,
        blend: (mode: ParticleBlendMode, names: BlendPipelineNames)
    ) throws -> any MTLRenderPipelineState {
        let (mode, names) = blend
        let vertexFunction = MTL4LibraryFunctionDescriptor()
        vertexFunction.library = library
        vertexFunction.name = names.vertex
        let fragmentFunction = MTL4LibraryFunctionDescriptor()
        fragmentFunction.library = library
        let mixesInGamma = mode == .alpha && names.fragment == "particleFragment"
        fragmentFunction.name = !mixesInGamma ? names.fragment
            : view.colorPixelFormat == .rgba16Float ? "particleFragmentGammaMix"
            : "particleFragmentGammaMixDithered"
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = "\(names.label).\(mode)"
        descriptor.rasterSampleCount = view.sampleCount
        descriptor.vertexFunctionDescriptor = vertexFunction
        descriptor.fragmentFunctionDescriptor = fragmentFunction
        guard let color = descriptor.colorAttachments[0] else {
            throw RendererError.pipelineAttachmentMissing
        }
        color.pixelFormat = view.colorPixelFormat
        color.blendingState = mixesInGamma ? .disabled : .enabled
        switch mode {
        case .alpha:
            color.sourceRGBBlendFactor = .sourceAlpha
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        case .additive:
            color.sourceRGBBlendFactor = .sourceAlpha
            color.destinationRGBBlendFactor = .one
        case .additiveOne:
            color.sourceRGBBlendFactor = .one
            color.destinationRGBBlendFactor = .one
        case .multiply:
            color.sourceRGBBlendFactor = .destinationColor
            color.destinationRGBBlendFactor = .zero
        }
        color.rgbBlendOperation = .add
        color.sourceAlphaBlendFactor = .one
        color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
        color.alphaBlendOperation = .add
        return try compiler.makeRenderPipelineState(descriptor: descriptor)
    }

    /// The scene's material depth states, then the water one. Metal 4 binds the depth
    /// attachment format at pass time (MTKView `depth32Float`), not in the pipeline.
    static func makeDepthStates(
        device: any MTLDevice
    ) throws -> (MaterialDepthStates, any MTLDepthStencilState) {
        try (MaterialDepthStates(device: device), makeWaterDepthState(device: device))
    }

    /// Water tests opaque depth but does not write depth while blending. It marks its pixels
    /// for the thin-feature hold, as do the blended effects that share this state.
    static func makeWaterDepthState(device: any MTLDevice) throws
        -> any MTLDepthStencilState
    {
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.label = "WaterReadOnlyDepth"
        descriptor.depthCompareFunction = .less
        descriptor.isDepthWriteEnabled = false
        MaterialDepthStates.markStencil(descriptor, with: .heldOut)
        guard let state = device.makeDepthStencilState(descriptor: descriptor) else {
            throw RendererError.depthStateAllocationFailed
        }
        return state
    }

    /// Mipmapped trilinear + anisotropic sampler, repeat addressing (world
    /// textures tile). Argument-table binding needs the GPU resource ID.
    public static func makeSampler(device: any MTLDevice) throws -> any MTLSamplerState {
        let descriptor = MTLSamplerDescriptor()
        descriptor.label = "TrilinearAniso"
        descriptor.minFilter = .linear
        descriptor.magFilter = .linear
        descriptor.mipFilter = .linear
        descriptor.maxAnisotropy = 8
        descriptor.sAddressMode = .repeat
        descriptor.tAddressMode = .repeat
        descriptor.supportArgumentBuffers = true
        guard let sampler = device.makeSamplerState(descriptor: descriptor) else {
            throw RendererError.samplerAllocationFailed
        }
        return sampler
    }
}
