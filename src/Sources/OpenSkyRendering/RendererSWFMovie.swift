// Per-movie GPU package for the SWF layer. Static parts (shapes, bitmaps, gradient ramp,
// glyph atlas) are built once in RendererSWFBuild.swift. `update(scene:device:)`
// replaces only the command stream and text plans when AS2 changes the display list.
// Rings grow, never shrink. Swapped by `Renderer.setSWFMovie`; encode in RendererSWFPass.swift.

public import Metal
public import OpenSkyFormatsSWF
import OpenSkyRenderResources
public import OpenSkyShaderTypes
import simd

nonisolated public final class SWFMovieResources {
    /// A shape fill resolved to renderer terms at build time.
    public enum ResolvedFill: Sendable {
        case solid(SIMD4<Float>)
        /// `toUV` maps shape-local twips to normalized texture coordinates.
        case bitmap(characterId: UInt16, toUV: SWFTransform, tiled: Bool)
        /// `toSquare` maps shape-local twips to the -1..1 gradient square. `focal` is the
        /// focal point of a focal radial fill, nil for any other gradient.
        case gradient(
            row: Int, toSquare: SWFTransform, radial: Bool, focal: Float?,
            spread: SWFGradientSpread
        )
    }

    public struct RunEntry: Sendable {
        public let vertexStart: Int
        public let vertexCount: Int
        public let fill: ResolvedFill
    }

    /// One shape's slice of the shared vertex buffer. The whole range backs
    /// mask draws; the runs back per-fill content draws.
    public struct ShapeEntry: Sendable {
        public let vertexStart: Int
        public let vertexCount: Int
        public let runs: [RunEntry]
        /// Shape-local twips.
        var bounds: SWFPixelBox?
    }

    public struct BitmapEntry {
        public let texture: any MTLTexture
        public let premultiplied: Bool
    }

    /// One text draw planned for the current command stream: resolved font,
    /// atlas key, and the twip-space glyph placements (viewport-independent).
    public struct PlannedTextRun: Sendable {
        let font: SWFFontDefinition
        /// The bold or italic the font's own glyphs do not have.
        var made = SWFFontStyle.plain
        let fontKey: Int
        let emTwips: Float
        let color: SIMD4<Float>
        public let glyphs: [SWFGlyphPlacement]
        /// The text-local y, in twips, where the field's bottom edge cuts the glyphs.
        var clipBottom: Float?
        /// Exported bitmaps an HTML field draws in its lines, such as key art.
        var inlineImages: [SWFInlineImagePlacement] = []
    }

    public let scene: SWFMovieScene
    /// Namespaces this package's glyph-atlas font keys, so releasing the
    /// package can evict exactly its glyphs from the shared atlas.
    public let generation: Int
    /// The current draw-command stream: frame 1 at build, then whatever the AS2
    /// runtime last produced.
    public private(set) var commands: [SWFSceneCommand]
    /// Whether a part of the movie draws on its own first.
    var hasLayers: Bool {
        commands.contains { command in
            if case .beginLayer = command { true } else { false }
        }
    }

    public let shapes: [UInt16: ShapeEntry]
    public let bitmaps: [UInt16: BitmapEntry]
    /// nil when the movie has no gradient fills (fallback ramp binds instead).
    public let gradientTexture: any MTLTexture?
    public let gradientRowCount: Int
    /// Command index -> planned text runs for text draws.
    public private(set) var textPlans: [Int: [PlannedTextRun]]
    public let vertexBuffer: any MTLBuffer
    public private(set) var glyphVertexBuffer: any MTLBuffer
    public private(set) var uniformBuffer: any MTLBuffer
    /// Per-frame draw slots in the uniform ring. Headroomed over the current
    /// stream so an ordinary display-list change needs no reallocation; encode
    /// counts anything beyond it as skipped.
    public private(set) var drawCapacity: Int
    public private(set) var glyphQuadCapacity: Int
    /// States of the movie each frame encodes, each in its own ring region: 4 while the
    /// book draws its four pages from the movie, else 1.
    public private(set) var subframes = 1
    /// Fills/texts unresolvable when the current stream was planned (missing
    /// fonts, degenerate matrices) plus the flattener's own skips; folded into
    /// the per-frame skipped stat.
    public private(set) var buildSkipped: Int

    /// Skips owned by the static shape build, which updates never revisit.
    private let shapeSkipped: Int
    private let planner: SWFMovieResources.TextPlanner

    public var residencyAllocations: [any MTLAllocation] {
        var allocations: [any MTLAllocation] = [vertexBuffer, glyphVertexBuffer, uniformBuffer]
        allocations.append(contentsOf: bitmaps.values.map(\.texture))
        if let gradientTexture {
            allocations.append(gradientTexture)
        }
        return allocations
    }

    public init(device: any MTLDevice, scene: SWFMovieScene, generation: Int) throws {
        self.scene = scene
        self.generation = generation
        let flattened = SWFScene.build(movie: scene.movie)
        commands = flattened.commands
        var builder = SWFMovieResources.ShapeBuilder(scene: scene)
        builder.buildShapes()
        shapes = builder.shapes
        shapeSkipped = builder.skipped
        planner = SWFMovieResources.TextPlanner(scene: scene, generation: generation)
        textPlans = planner.plan(commands: flattened.commands)
        gradientRowCount = builder.gradientRows.count
        buildSkipped = builder.skipped + planner.skipped + flattened.skippedPlacements
        bitmaps = try SWFMovieResources.Textures.makeBitmaps(device: device, movie: scene.movie)
        gradientTexture = try SWFMovieResources.Textures.makeGradientRamp(
            device: device, rows: builder.gradientRows
        )
        let needed = Self.capacities(
            commands: flattened.commands, shapes: builder.shapes, plans: textPlans
        )
        drawCapacity = Self.headroom(needed.draws)
        glyphQuadCapacity = Self.headroom(needed.glyphs)
        vertexBuffer = try Self.makeVertexBuffer(
            device: device, vertices: builder.vertices, label: "SWFShapeVertices"
        )
        glyphVertexBuffer = try Self.makeGlyphBuffer(device: device, capacity: glyphQuadCapacity)
        uniformBuffer = try Self.makeUniformRing(device: device, capacity: drawCapacity)
    }

    /// Sizes the rings for `count` movie states a frame. Returns the buffers to retire.
    func setSubframes(_ count: Int, device: any MTLDevice) throws -> [any MTLAllocation] {
        let count = max(1, count)
        guard count != subframes else { return [] }
        let uniforms = try Self.makeUniformRing(device: device, capacity: drawCapacity * count)
        let glyphs = try Self.makeGlyphBuffer(device: device, capacity: glyphQuadCapacity * count)
        let retiring: [any MTLAllocation] = [uniformBuffer, glyphVertexBuffer]
        uniformBuffer = uniforms
        glyphVertexBuffer = glyphs
        subframes = count
        return retiring
    }

    /// Replaces the command stream and its text plans, growing the rings when
    /// the new stream needs more slots than the old one. Returns the buffers
    /// the caller must retire (empty when nothing grew), so the renderer can
    /// keep them alive until in-flight frames drain.
    func update(
        scene newScene: SWFScene,
        device: any MTLDevice
    ) throws -> [any MTLAllocation] {
        let plans = planner.plan(commands: newScene.commands)
        let needed = Self.capacities(
            commands: newScene.commands, shapes: shapes, plans: plans
        )
        var retiring: [any MTLAllocation] = []
        if needed.draws > drawCapacity {
            let capacity = Self.headroom(needed.draws)
            let buffer = try Self.makeUniformRing(device: device, capacity: capacity * subframes)
            retiring.append(uniformBuffer)
            uniformBuffer = buffer
            drawCapacity = capacity
        }
        if needed.glyphs > glyphQuadCapacity {
            let capacity = Self.headroom(needed.glyphs)
            let buffer = try Self.makeGlyphBuffer(device: device, capacity: capacity * subframes)
            retiring.append(glyphVertexBuffer)
            glyphVertexBuffer = buffer
            glyphQuadCapacity = capacity
        }
        commands = newScene.commands
        textPlans = plans
        buildSkipped = shapeSkipped + planner.skipped + newScene.skippedPlacements
        return retiring
    }

    /// Ring slots for a stream that needs `count`: half again, never below a
    /// floor, so ordinary display-list churn never reallocates.
    public static func headroom(_ count: Int) -> Int {
        max(64, count + count / 2)
    }

    /// Exact per-frame draw + glyph-quad upper bounds for a command stream.
    public static func capacities(
        commands: [SWFSceneCommand],
        shapes: [UInt16: ShapeEntry],
        plans: [Int: [PlannedTextRun]]
    ) -> (draws: Int, glyphs: Int) {
        var draws = 0
        var glyphs = 0
        for (index, command) in commands.enumerated() {
            switch command {
            case let .beginClip(masks), let .endClip(masks):
                draws += masks.count
            case .beginLayer:
                draws += SWFFrameBuilder.layerDraws
                glyphs += SWFFrameBuilder.layerQuads
            case .endLayer:
                break
            case let .draw(item, _):
                switch item.content {
                case let .shape(id):
                    draws += shapes[id]?.runs.count ?? 0
                case .staticText, .editText:
                    let runs = plans[index] ?? []
                    draws += runs.count
                    glyphs += runs.reduce(0) { $0 + $1.glyphs.count + $1.inlineImages.count }
                    draws += runs.reduce(0) { $0 + $1.inlineImages.count }
                }
            }
        }
        return (draws, glyphs)
    }

    private static func makeUniformRing(
        device: any MTLDevice,
        capacity: Int
    ) throws -> any MTLBuffer {
        try GPUFactory.makeUniformBuffer(
            device: device,
            length: max(1, capacity) * Renderer.alignedSWFUniformsSize
                * GPUFactory.maxFramesInFlight,
            label: "SWFDrawUniforms"
        )
    }

    private static func makeGlyphBuffer(
        device: any MTLDevice,
        capacity: Int
    ) throws -> any MTLBuffer {
        try GPUFactory.makeUniformBuffer(
            device: device,
            length: max(1, capacity) * 6 * MemoryLayout<SWFVertex>.stride
                * GPUFactory.maxFramesInFlight,
            label: "SWFGlyphVertices"
        )
    }

    private static func makeVertexBuffer(
        device: any MTLDevice,
        vertices: [SWFVertex],
        label: String
    ) throws -> any MTLBuffer {
        let length = max(1, vertices.count) * MemoryLayout<SWFVertex>.stride
        let buffer = try GPUFactory.makeUniformBuffer(device: device, length: length, label: label)
        vertices.withUnsafeBytes { bytes in
            guard let base = bytes.baseAddress else { return }
            unsafe buffer.contents().copyMemory(from: base, byteCount: bytes.count)
        }
        return buffer
    }
}
