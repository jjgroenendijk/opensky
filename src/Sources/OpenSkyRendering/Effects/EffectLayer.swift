// The renderer's half of visual effects: short-lived world models (effect art,
// debris, hazard models) drawn through the instanced scene path, and membrane
// overlays drawn additively over an actor's meshes. The runtimes that decide what
// is live sit above; they hand this layer placements and membranes each frame.
// See docs/opensky/rendering/visual-effects.md.

public import Metal
import MetalKit
import OpenSkyRenderCore
import OpenSkyRenderResources
public import OpenSkyShaderTypes
import simd

/// What a membrane covers: the player's body or one placed actor, or only the
/// unskinned meshes, such as a held weapon, of either.
nonisolated public enum MembraneTarget: Hashable, Sendable {
    case player
    /// The `ACHR` FormID the actor's placements carry as `RenderPlacement.owner`.
    case actor(UInt32)
    case playerWeapon
    case actorWeapon(UInt32)
    /// Only the weapon in one hand; a bow counts as the right one.
    case playerHandWeapon(offHand: Bool)
    case actorHandWeapon(UInt32, offHand: Bool)

    var isWeapon: Bool {
        switch self {
        case .playerWeapon, .actorWeapon, .playerHandWeapon, .actorHandWeapon: true
        case .player, .actor: false
        }
    }
}

/// One membrane overlay for one frame. Colors are linear.
nonisolated public struct MembraneDraw: Equatable, Sendable {
    public let target: MembraneTarget
    public let fill: SIMD3<Float>
    public let edge: SIMD3<Float>
    /// The exponent that narrows the edge glow to grazing angles.
    public let edgeFalloff: Float
    public var fillAlpha: Float = 1
    public var edgeAlpha: Float = 1
    /// `ICON` and `NAM8`, relative to `textures\`.
    public var fillTexture: String?
    public var paletteTexture: String?
    public var paletteColor = false
    public var paletteAlpha = false
    public var uvScale: SIMD2<Float> = .one
    public var uvOffset: SIMD2<Float> = .zero
    /// The holes reference, 0 to 1: pixels with a lower alpha are thrown away.
    public var alphaReference: Float = 0
    /// `NAM7`: the target's own meshes are cut where its green is below the reference.
    public var holesTexture: String?
    /// The fill colour scale; it multiplies the fill colour, or the palette colour.
    public var colorScale: Float = 1
    /// The palette's v for its colour: the fill colour's red, 0 to 1.
    public var paletteRow: Float = 0
    /// Only geometry with a FaceGen detail map or a skin tint, that is skin and face.
    public var skinOnly = false
    /// On a weapon, only its first blood or decal shape, else the whole weapon.
    public var bloodGeometry = false

    /// The shader's view of the flags (`MembraneFlag`).
    var shaderFlags: UInt32 {
        (fillTexture == nil ? 0 : 1) | (paletteTexture != nil && paletteColor ? 2 : 0)
            | (paletteTexture != nil && paletteAlpha ? 4 : 0)
    }

    public init(
        target: MembraneTarget,
        fill: SIMD3<Float>,
        edge: SIMD3<Float>,
        edgeFalloff: Float
    ) {
        self.target = target
        self.fill = fill
        self.edge = edge
        self.edgeFalloff = edgeFalloff
    }
}

/// One texture's decals in the shared decal buffer.
nonisolated public struct DecalBatch {
    public let texture: any MTLTexture
    public let instances: [DecalInstance]
    /// Drawn as a box onto the scene depth, so the mark wraps around a body or the ground.
    public let projected: Bool
    /// A projected batch marks only skinned meshes; a world one marks everything else.
    public let onSkin: Bool
    /// The texture set's height map, for parallax.
    public let heightTexture: (any MTLTexture)?

    public init(
        texture: any MTLTexture, instances: [DecalInstance], projected: Bool = false,
        onSkin: Bool = true, heightTexture: (any MTLTexture)? = nil
    ) {
        self.texture = texture
        self.instances = instances
        self.projected = projected
        self.onSkin = onSkin
        self.heightTexture = heightTexture
    }
}

/// The effect models, the membrane pipelines, and their uniform ring.
public final class EffectLayer {
    /// At most this many membranes draw in one frame; the rest wait.
    public static let membraneLimit = 16
    static let uniformStride = (MemoryLayout<MembraneUniforms>.size + 0xFF) & -0x100

    /// The effect models of the current frame. Set through `Renderer.setEffectPlacements`.
    public internal(set) var scene = RenderScene(instances: [])
    public var membranes: [MembraneDraw] = []
    /// The membranes' fill, palette, and holes textures by their `textures\` path.
    var membraneTextures: [String: any MTLTexture] = [:]
    /// The targets a holes texture cuts this frame (`RendererMembraneHoles.swift`).
    var holes = MembraneHolesFrame()
    /// The strength of the blood on each bloody weapon. Set through `Renderer.setBloodyWeapons`.
    public internal(set) var bloodyWeapons: [MembraneTarget: Float] = [:]
    /// The loading screen's object. While set, the world does not draw.
    public internal(set) var loadingCover: RenderScene?
    /// The cover's own camera, when it is a scene apart from the world.
    public internal(set) var loadingCoverCamera: LoadingCoverCamera?
    /// The cover's own image space, which replaces the world's while the cover shows.
    var loadingCoverImageSpace: ImageSpaceParameters?
    /// Wall time for the cover's particle systems, which run while a menu pauses the world.
    var loadingCoverClock = FrameSimClock()
    /// The time of the cover's scene, which its material animations run on.
    var loadingCoverSeconds: Float = 0
    /// The planes the projection was last built with; the cover's camera has its own.
    var adoptedClipPlanes = Renderer.worldClipPlanes
    /// Membranes the last frame drew, for the readout.
    public internal(set) var lastMembraneDraws = 0
    /// The particle systems of effect models, simulated like the scene's.
    public internal(set) var particles: [ParticlePlayback] = []
    /// Effect shader particles (`RendererShaderParticles.swift`).
    var shaderParticles = ShaderParticleBatches()
    /// The decals, one batch per texture, in `decalBuffer` order.
    public internal(set) var decalBatches: [DecalBatch] = []
    var decalBuffer: any MTLBuffer?
    /// Decals the last frame drew, for the readout.
    var lastDecalDraws = 0

    /// See `Renderer.worldMapClouds`.
    var worldMapClouds: WorldMapClouds?
    var worldMapCloudClock = WorldMapCloudClock()
    /// The unlit scene a menu draws in place of the world, such as the perk sky.
    public let menuScene: MenuSceneResources
    /// The book menu's 3D book (`BookModelLayer.swift`).
    public let bookModel: BookModelLayer
    let staticPipeline: any MTLRenderPipelineState
    let skinnedPipeline: any MTLRenderPipelineState
    let morphedPipeline: any MTLRenderPipelineState
    let decalPipeline: any MTLRenderPipelineState
    let projectedDecalPipeline: any MTLRenderPipelineState
    let depthState: any MTLDepthStencilState
    /// No depth test: a projected decal's far faces lie behind the surface it marks.
    let projectedDecalDepthState: any MTLDepthStencilState
    let uniformBuffer: any MTLBuffer
    /// Screen blood quads (`ScreenBlood.swift`).
    public let screenBlood: ScreenBloodLayer
    /// A playing movie over the frame (`MovieLayer.swift`).
    public let movie: MovieLayer

    init(
        device: any MTLDevice, library: any MTLLibrary, view: MTKView, compiler: PipelineCache
    ) throws {
        func make(
            _ vertex: String,
            _ layout: MTLVertexDescriptor
        ) throws -> any MTLRenderPipelineState {
            try Self.makePipeline(
                (vertex, layout), library: library, compiler: compiler, view: view
            )
        }
        staticPipeline = try make("staticMeshVertex", StaticVertexLayout.vertexDescriptor())
        skinnedPipeline = try make("skinnedMeshVertex", SkinVertexLayout.vertexDescriptor())
        morphedPipeline = try make(
            "morphedSkinnedMeshVertex", MorphVertexLayout.vertexDescriptor()
        )
        decalPipeline = try Self.makeDecalPipeline(
            "decal", library: library, compiler: compiler, view: view
        )
        projectedDecalPipeline = try Self.makeDecalPipeline(
            "projectedDecal", library: library, compiler: compiler, view: view
        )
        screenBlood = try ScreenBloodLayer(
            device: device, library: library, view: view, compiler: compiler
        )
        movie = try MovieLayer(device: device, library: library, view: view, compiler: compiler)
        menuScene = try MenuSceneResources(
            device: device, library: library, view: view, compiler: compiler
        )
        bookModel = try BookModelLayer(library: library, view: view, compiler: compiler)
        let depth = MTLDepthStencilDescriptor()
        depth.label = "MembraneDepth"
        depth.depthCompareFunction = .lessEqual
        depth.isDepthWriteEnabled = false
        guard let state = device.makeDepthStencilState(descriptor: depth) else {
            throw RendererError.depthStateAllocationFailed
        }
        depthState = state
        let always = MTLDepthStencilDescriptor()
        always.label = "ProjectedDecalDepth"
        always.depthCompareFunction = .always
        always.isDepthWriteEnabled = false
        // The game marks only the skinned mesh, so the box draws where a skin set the bit.
        let skin = MTLStencilDescriptor()
        skin.stencilCompareFunction = .equal
        skin.readMask = MaterialDepthStates.skinStencilBit
        skin.writeMask = 0
        always.frontFaceStencil = skin
        always.backFaceStencil = skin
        guard let projected = device.makeDepthStencilState(descriptor: always) else {
            throw RendererError.depthStateAllocationFailed
        }
        projectedDecalDepthState = projected
        guard
            let buffer = device.makeBuffer(
                length: Self.uniformStride * Self.membraneLimit * GPUFactory.maxFramesInFlight,
                options: .storageModeShared
            )
        else { throw RendererError.bufferAllocationFailed }
        buffer.label = "MembraneUniforms"
        uniformBuffer = buffer
    }

    /// The buffers that stay resident for the renderer's life.
    var residentBuffers: [any MTLAllocation] {
        [uniformBuffer, screenBlood.vertexBuffer, movie.vertexBuffer, bookModel.uniformBuffer]
    }

    /// Blends over the surface by the decal's alpha.
    private static func makeDecalPipeline(
        _ name: String,
        library: any MTLLibrary,
        compiler: PipelineCache,
        view: MTKView
    ) throws -> any MTLRenderPipelineState {
        let vertexFunction = MTL4LibraryFunctionDescriptor()
        vertexFunction.library = library
        vertexFunction.name = name + "Vertex"
        let fragment = MTL4LibraryFunctionDescriptor()
        fragment.library = library
        fragment.name = name + "Fragment"
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = name
        descriptor.rasterSampleCount = view.sampleCount
        descriptor.vertexFunctionDescriptor = vertexFunction
        descriptor.fragmentFunctionDescriptor = fragment
        guard let color = descriptor.colorAttachments[0] else {
            throw RendererError.pipelineAttachmentMissing
        }
        color.pixelFormat = view.colorPixelFormat
        color.blendingState = .enabled
        color.sourceRGBBlendFactor = .sourceAlpha
        color.destinationRGBBlendFactor = .oneMinusSourceAlpha
        color.sourceAlphaBlendFactor = .zero
        color.destinationAlphaBlendFactor = .one
        return try compiler.makeRenderPipelineState(descriptor: descriptor)
    }

    /// Additive: the membrane only ever brightens what is under it.
    private static func makePipeline(
        _ stage: (vertex: String, layout: MTLVertexDescriptor),
        library: any MTLLibrary,
        compiler: PipelineCache,
        view: MTKView
    ) throws -> any MTLRenderPipelineState {
        let (vertex, layout) = stage
        let vertexFunction = MTL4LibraryFunctionDescriptor()
        vertexFunction.library = library
        vertexFunction.name = vertex
        let fragment = MTL4LibraryFunctionDescriptor()
        fragment.library = library
        fragment.name = "membraneFragment"
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = "Membrane \(vertex)"
        descriptor.rasterSampleCount = view.sampleCount
        descriptor.vertexFunctionDescriptor = vertexFunction
        descriptor.fragmentFunctionDescriptor = fragment
        descriptor.vertexDescriptor = layout
        guard let color = descriptor.colorAttachments[0] else {
            throw RendererError.pipelineAttachmentMissing
        }
        // The fragment adds stored values itself (docs/opensky/rendering/image-space.md#blending).
        color.pixelFormat = view.colorPixelFormat
        return try compiler.makeRenderPipelineState(descriptor: descriptor)
    }
}
