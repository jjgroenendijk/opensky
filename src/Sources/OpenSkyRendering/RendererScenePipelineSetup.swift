// Scene-specific Metal pipeline construction split from shared renderer setup.

public import Metal
public import MetalKit
public import OpenSkyRenderResources
public import OpenSkyShaderTypes

/// The render-debug pipeline set: one per geometry path. The channel is a
/// `FrameUniforms` field, so mode changes rebuild nothing. A zero alpha threshold
/// discards nothing, so the alpha-test variant also serves opaque groups.
nonisolated public struct DebugRenderPipelines: Sendable {
    public let staticMesh: any MTLRenderPipelineState
    public let skinned: any MTLRenderPipelineState
    public let morphedSkinned: any MTLRenderPipelineState
    public let terrain: any MTLRenderPipelineState
    public let grass: any MTLRenderPipelineState
    public let water: any MTLRenderPipelineState
}

/// One debug pipeline's recipe: the two function names, the vertex layout, and
/// whether its fragment declares the alpha-test constant. `alphaTest` is nil for
/// the fragment functions that declare no such constant (terrain, grass, water);
/// setting one there would fail specialization.
nonisolated public struct DebugPipelineRecipe {
    public let label: String
    public let vertex: String
    public let fragment: String
    public let alphaTest: Bool?
    public let layout: MTLVertexDescriptor
}

extension Renderer {
    /// A fragment function specialized on its constants. `FunctionConstantDebugView` must
    /// be defined even in shipping pipelines (Metal aborts otherwise); false folds it away.
    /// `alphaTest` is nil for terrain, grass and water, which declare no such constant.
    public static func specializedFragment(
        _ name: String,
        library: any MTLLibrary,
        debugView: Bool,
        alphaTest: Bool? = nil,
        enabling optional: [FunctionConstantIndex] = []
    ) -> MTL4SpecializedFunctionDescriptor {
        let function = MTL4LibraryFunctionDescriptor()
        function.library = library
        function.name = name
        let constants = MTLFunctionConstantValues()
        var debugEnabled = debugView
        unsafe constants.setConstantValue(
            &debugEnabled, type: .bool, index: FunctionConstantIndex.debugView.rawValue
        )
        if var alphaTest {
            unsafe constants.setConstantValue(
                &alphaTest, type: .bool, index: FunctionConstantIndex.alphaTest.rawValue
            )
        }
        // Optional constants: a pipeline that leaves one out compiles as before.
        var enabled = true
        for index in optional {
            unsafe constants.setConstantValue(&enabled, type: .bool, index: index.rawValue)
        }
        let specialized = MTL4SpecializedFunctionDescriptor()
        specialized.functionDescriptor = function
        specialized.constantValues = constants
        return specialized
    }

    /// Builds the five debug pipelines. Each specializes its fragment function
    /// with `FunctionConstantDebugView` defined as true; the shipping pipelines
    /// leave it undefined, which is what keeps their compiled code unchanged.
    public static func makeDebugPipelines(
        library: any MTLLibrary,
        compiler: PipelineCache,
        view: MTKView
    ) throws -> DebugRenderPipelines {
        func make(_ recipe: DebugPipelineRecipe) throws -> any MTLRenderPipelineState {
            try makeDebugPipeline(
                recipe, library: library, compiler: compiler, view: view
            )
        }
        return try DebugRenderPipelines(
            staticMesh: make(DebugPipelineRecipe(
                label: "DebugStatic", vertex: "staticMeshVertex",
                fragment: "staticMeshFragment", alphaTest: true,
                layout: StaticVertexLayout.vertexDescriptor()
            )),
            skinned: make(DebugPipelineRecipe(
                label: "DebugSkinned", vertex: "skinnedMeshVertex",
                fragment: "staticMeshFragment", alphaTest: true,
                layout: SkinVertexLayout.vertexDescriptor()
            )),
            morphedSkinned: make(DebugPipelineRecipe(
                label: "DebugMorphedSkinned", vertex: "morphedSkinnedMeshVertex",
                fragment: "staticMeshFragment", alphaTest: true,
                layout: MorphVertexLayout.vertexDescriptor()
            )),
            terrain: make(DebugPipelineRecipe(
                label: "DebugTerrain", vertex: "terrainVertex",
                fragment: "terrainFragment", alphaTest: nil,
                layout: TerrainVertexLayout.vertexDescriptor()
            )),
            grass: make(DebugPipelineRecipe(
                label: "DebugGrass", vertex: "grassVertex",
                fragment: "grassFragment", alphaTest: nil,
                layout: StaticVertexLayout.vertexDescriptor()
            )),
            water: make(DebugPipelineRecipe(
                label: "DebugWater", vertex: "waterVertex",
                fragment: "waterFragment", alphaTest: nil,
                layout: StaticVertexLayout.vertexDescriptor()
            ))
        )
    }

    /// The water debug variant deliberately drops the blend state its shipping
    /// twin carries: a debug channel answers "what is here", and blending the
    /// answer with the terrain underneath would make the water plane invisible
    /// in exactly the modes meant to find it.
    private static func makeDebugPipeline(
        _ recipe: DebugPipelineRecipe,
        library: any MTLLibrary,
        compiler: PipelineCache,
        view: MTKView
    ) throws -> any MTLRenderPipelineState {
        let vertexFunction = MTL4LibraryFunctionDescriptor()
        vertexFunction.library = library
        vertexFunction.name = recipe.vertex
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = recipe.label
        descriptor.rasterSampleCount = view.sampleCount
        descriptor.vertexFunctionDescriptor = vertexFunction
        descriptor.fragmentFunctionDescriptor = specializedFragment(
            recipe.fragment, library: library, debugView: true, alphaTest: recipe.alphaTest
        )
        descriptor.vertexDescriptor = recipe.layout
        descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
        return try compiler.makeRenderPipelineState(descriptor: descriptor)
    }

    public static func makeGrassPipeline(
        library: any MTLLibrary,
        compiler: PipelineCache,
        view: MTKView
    ) throws -> any MTLRenderPipelineState {
        let vertex = MTL4LibraryFunctionDescriptor()
        vertex.library = library
        vertex.name = "grassVertex"
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = "GrassInstanced"
        descriptor.rasterSampleCount = view.sampleCount
        descriptor.vertexFunctionDescriptor = vertex
        descriptor.fragmentFunctionDescriptor = specializedFragment(
            "grassFragment", library: library, debugView: false
        )
        descriptor.vertexDescriptor = StaticVertexLayout.vertexDescriptor()
        descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
        return try compiler.makeRenderPipelineState(descriptor: descriptor)
    }

    /// The object, mesh, and fragment stages of mesh-shader grass. The fragment stage is the
    /// classic grass fragment, so both paths shade alike.
    static func makeMeshGrassPipeline(
        library: any MTLLibrary,
        compiler: PipelineCache,
        colorFormat: MTLPixelFormat,
        sampleCount: Int
    ) throws -> any MTLRenderPipelineState {
        func function(_ name: String) -> MTL4LibraryFunctionDescriptor {
            let function = MTL4LibraryFunctionDescriptor()
            function.library = library
            function.name = name
            return function
        }
        let descriptor = MTL4MeshRenderPipelineDescriptor()
        descriptor.label = "GrassMeshlets"
        descriptor.rasterSampleCount = sampleCount
        descriptor.objectFunctionDescriptor = function("grassMeshletObject")
        descriptor.meshFunctionDescriptor = function("grassMeshletMesh")
        descriptor.fragmentFunctionDescriptor = specializedFragment(
            "grassFragment", library: library, debugView: false
        )
        descriptor.maxTotalThreadsPerObjectThreadgroup = meshGrassObjectThreads
        descriptor.maxTotalThreadsPerMeshThreadgroup = meshGrassMeshThreads
        // One mesh threadgroup per kept pair, so at most one per object thread.
        descriptor.maxTotalThreadgroupsPerMeshGrid = meshGrassObjectThreads
        // The object stage's `GrassMeshletPayload`: 32 instance-meshlet pairs.
        descriptor.payloadMemoryLength = MemoryLayout<UInt32>.stride * meshGrassObjectThreads
        descriptor.colorAttachments[0].pixelFormat = colorFormat
        return try compiler.makeRenderPipelineState(descriptor: descriptor)
    }

    public static func makeTerrainPipeline(
        library: any MTLLibrary,
        compiler: PipelineCache,
        view: MTKView,
        enabling optional: [FunctionConstantIndex] = []
    ) throws -> any MTLRenderPipelineState {
        let vertex = MTL4LibraryFunctionDescriptor()
        vertex.library = library
        vertex.name = "terrainVertex"
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = optional.isEmpty ? "TerrainSplat" : "TerrainSplatRayTraced"
        descriptor.rasterSampleCount = view.sampleCount
        descriptor.vertexFunctionDescriptor = vertex
        descriptor.fragmentFunctionDescriptor = specializedFragment(
            "terrainFragment", library: library, debugView: false, enabling: optional
        )
        descriptor.vertexDescriptor = TerrainVertexLayout.vertexDescriptor()
        descriptor.colorAttachments[0].pixelFormat = view.colorPixelFormat
        return try compiler.makeRenderPipelineState(descriptor: descriptor)
    }
}

/// Which static-mesh fragment a mesh pipeline draws with.
nonisolated public struct MeshPipelineVariant: Sendable {
    public var alphaTest: Bool
    public var skinned = false
    public var morphed = false
    /// Straight-alpha blending over the frame, with the fragment's alpha written.
    public var blended = false
    /// With `blended`: the colour adds to the frame. The fragment applies the source factor.
    public var additive = false
    /// For groups that `SolidSurfaceRule` accepts: the fragment drops no pixel.
    public var solid = false
    /// With `solid`: for groups that `SolidSurfaceRule.isPlain` accepts.
    public var plain = false
    /// Optional constants the variant defines as true.
    public var enabling: [FunctionConstantIndex] = []

    public init(
        alphaTest: Bool, skinned: Bool = false, morphed: Bool = false, blended: Bool = false
    ) {
        self.alphaTest = alphaTest
        self.skinned = skinned
        self.morphed = morphed
        self.blended = blended
    }
}

nonisolated extension MeshPipelineVariant {
    fileprivate var surfaceLabel: String {
        if additive {
            return "Additive"
        }
        if blended {
            return "Blended"
        }
        if alphaTest {
            return "AlphaTest"
        }
        return plain ? "Plain" : (solid ? "Solid" : "Opaque")
    }
}

extension Renderer {
    public static func makeMeshPipeline(
        _ variant: MeshPipelineVariant,
        library: any MTLLibrary,
        compiler: PipelineCache,
        view: MTKView
    ) throws -> any MTLRenderPipelineState {
        let vertexFunction = MTL4LibraryFunctionDescriptor()
        vertexFunction.library = library
        vertexFunction.name = variant.morphed ? "morphedSkinnedMeshVertex"
            : (variant.skinned ? "skinnedMeshVertex" : "staticMeshVertex")
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = (variant.morphed ? "MorphedSkinnedMesh"
            : (variant.skinned ? "SkinnedMesh" : "StaticMesh")) + variant.surfaceLabel
            + (variant.enabling.isEmpty ? "" : "RayTraced")
        descriptor.rasterSampleCount = view.sampleCount
        descriptor.vertexFunctionDescriptor = vertexFunction
        descriptor.fragmentFunctionDescriptor = specializedFragment(
            "staticMeshFragment", library: library, debugView: false,
            alphaTest: variant.alphaTest,
            enabling: variant.enabling + (variant.blended ? [.alphaBlend] : [])
                + (variant.solid ? [.solidSurface] : [])
                + (variant.plain ? [.plainSurface] : [])
        )
        descriptor.vertexDescriptor = variant.morphed ? MorphVertexLayout.vertexDescriptor()
            : (variant.skinned
                ? SkinVertexLayout.vertexDescriptor() : StaticVertexLayout.vertexDescriptor())
        guard let color = descriptor.colorAttachments[0] else {
            throw RendererError.pipelineAttachmentMissing
        }
        color.pixelFormat = view.colorPixelFormat
        if variant.additive {
            color.blendingState = .enabled
            color.sourceRGBBlendFactor = .one
            color.destinationRGBBlendFactor = .one
            color.rgbBlendOperation = .add
            color.sourceAlphaBlendFactor = .zero
            color.destinationAlphaBlendFactor = .one
            color.alphaBlendOperation = .add
        }
        // A blended surface mixes with the colour behind it in its fragment function, in
        // gamma space (docs/skyrim/rendering/image-space.md#blending), so hardware blending stays
        // off.
        return try compiler.makeRenderPipelineState(descriptor: descriptor)
    }
}
