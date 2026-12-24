// The book menu's 3D book: the model a book's inventory art names, posed by the model's
// own behaviour graph on the menu's wall clock and placed in front of the camera. The
// page shapes take the page targets as their colour textures.
// See docs/skyrim/ui/books.md#the-3d-book.

import Foundation
@preconcurrency @unsafe public import Metal
public import OpenSkyBehavior
public import OpenSkyFormatsCore
import OpenSkyFormatsMesh
public import OpenSkyGameData
import OpenSkyRenderCore
public import OpenSkyRendering
public import OpenSkyRenderResources
import OpenSkyWorldInterface
public import simd

/// A book model and its behaviour project, decoded off the main actor.
nonisolated public struct LoadedBookModel: Sendable {
    /// The model with each page shape on its own page texture key.
    public let model: Model
    /// Nil for the error marker, which stands still.
    public let asset: BehaviorProjectAsset?
    public let referencePaths: [String: String]
    /// The texture on `Base Page1` before the page targets replace it: the blank paper.
    public let paperTexture: String?
    /// The `PageText` shape's UV range, where the movie stage is drawn on a page.
    public let pageTextUV: (min: SIMD2<Float>, max: SIMD2<Float>)?
    /// A model without all four page nodes is a note.
    public let isNote: Bool
    /// The middle of the model's box, which a book is centred on.
    public let centre: SIMD3<Float>
    /// The inventory marker's turn, radians about X, Y, and Z; nil without a marker.
    public let inventoryTurn: SIMD3<Float>?

    public init(
        model: Model, asset: BehaviorProjectAsset?, referencePaths: [String: String] = [:],
        paperTexture: String? = nil, pageTextUV: (min: SIMD2<Float>, max: SIMD2<Float>)? = nil,
        isNote: Bool, centre: SIMD3<Float> = .zero, inventoryTurn: SIMD3<Float>? = nil
    ) {
        self.model = model
        self.asset = asset
        self.referencePaths = referencePaths
        self.paperTexture = paperTexture
        self.pageTextUV = pageTextUV
        self.isNote = isNote
        self.centre = centre
        self.inventoryTurn = inventoryTurn
    }

    /// The page shape names, in page target order.
    public static let pageShapes = (1 ... 4).map { "Base Page\($0)" }

    /// The texture key page target `index` is bound under.
    public static func pageTextureKey(_ index: Int) -> String {
        "opensky book page \(index)"
    }

    /// What the game shows for a file that exists but cannot be read as a model.
    static let errorMarkerPath = "meshes\\marker_error.nif"

    /// Reads `meshPath`, a path under `meshes\`, and the project its graph data names.
    public static func load(files: any GameFileSource, meshPath: String) throws -> Self {
        let data = try files.contents(forPath: meshPath)
        guard let file = attempt({ try NIFFile(data: data) }) else {
            return try errorMarker(files)
        }
        guard let projectPath = NIFBehaviorGraphExtraData.projectPath(in: file) else {
            throw BookModelError.noBehaviourProject(meshPath)
        }
        let asset = try BehaviorProjectAsset.load(
            fileSystem: files, projectPath: projectPath
        )
        let plain = try file.model()
        let names = Set(plain.meshes.compactMap { $0.name?.lowercased() })
        let isNote = !pageShapes.allSatisfy { names.contains($0.lowercased()) }
        let paper = plain.meshes.first { $0.name?.lowercased() == "base page1" }
            .flatMap { plain.materials[$0.materialSlot].diffuseTexture }
        let surface = ModelSurfaceOverride(
            diffuseTexture: nil, normalTexture: nil, tint: nil,
            shapes: pageShapes.enumerated().map {
                .init(shapeName: $1, diffuseTexture: pageTextureKey($0), normalTexture: nil)
            }
        )
        let bounds = ModelBounds.containing(model: plain)
        return Self(
            model: surface.applied(to: plain),
            asset: asset,
            referencePaths: InstallBehaviorReferenceSource.index(
                files, rootPath: asset.behaviorPath
            ),
            paperTexture: paper,
            pageTextUV: pageTextRange(file),
            isNote: isNote,
            centre: bounds.map { ($0.min + $0.max) / 2 } ?? .zero,
            inventoryTurn: file.inventoryMarker?.rotation
        )
    }

    /// The marker has no page nodes, so the menu runs as a note.
    private static func errorMarker(_ files: any GameFileSource) throws -> Self {
        let file = try NIFFile(data: files.contents(forPath: errorMarkerPath))
        return try Self(
            model: file.model(), asset: nil, isNote: true,
            inventoryTurn: file.inventoryMarker?.rotation
        )
    }

    /// The UV range of the hidden `PageText` shape, or nil without one.
    static func pageTextRange(_ file: NIFFile) -> (min: SIMD2<Float>, max: SIMD2<Float>)? {
        guard
            let scene = attempt({ try NIFEffectScene(file: file) }),
            let node = scene.node(named: "PageText"),
            let shape = scene.shapes.first(where: { $0.node == node }), !shape.uvs.isEmpty
        else { return nil }
        let low = shape.uvs.reduce(SIMD2(repeating: Float.infinity)) { simd_min($0, $1) }
        let high = shape.uvs.reduce(SIMD2(repeating: -Float.infinity)) { simd_max($0, $1) }
        return (low, high)
    }
}

nonisolated public enum BookModelError: Error, Equatable, Sendable {
    case noBehaviourProject(String)
}

/// The book drawn in front of the camera while the book menu is open.
public final class BookModelRig {
    /// The behaviour graph and the bones it poses.
    private struct Motion {
        let animation: SkinnedPosePlayback
        let graph: BehaviorGraphInstance
        /// Loads clips off the main actor; each step takes the finished ones.
        let clips: InstallBehaviorClipSource
    }

    public let model: RenderModel
    /// Nil for a model that stands still.
    private let motion: Motion?
    public let isNote: Bool
    public let centre: SIMD3<Float>
    public let inventoryTurn: SIMD3<Float>?
    public private(set) var render: RenderScene
    public private(set) var transform = matrix_identity_float4x4

    /// Builds the GPU model with `pages` bound to the page shapes and starts the graph.
    public init(
        _ loaded: LoadedBookModel, device: any MTLDevice, files: any GameFileSource,
        textures: TextureProvider, pages: [any MTLTexture]
    ) throws {
        let provider: TextureProvider = { key, usage in
            if let key, let index = (0 ..< pages.count).first(where: {
                LoadedBookModel.pageTextureKey($0) == key
            }) {
                return pages[index]
            }
            return textures(key, usage)
        }
        let model = try RenderModel(
            device: device, model: loaded.model, textureProvider: provider
        ).posableCopy(device: device)
        self.model = model
        motion = loaded.asset.map { Self.motion($0, of: model, loaded: loaded, files: files) }
        isNote = loaded.isNote
        centre = loaded.centre
        inventoryTurn = loaded.inventoryTurn
        render = RenderScene(instances: [Self.placement(model, at: matrix_identity_float4x4)])
    }

    private static func motion(
        _ asset: BehaviorProjectAsset, of model: RenderModel, loaded: LoadedBookModel,
        files: any GameFileSource
    ) -> Motion {
        let worker = SerialAssetLoadWorker<String, SplineBehaviorClip>(
            queue: AssetLoadQueue.background,
            load: InstallBehaviorClipSource.load(fileSystem: files)
        )
        let clips = InstallBehaviorClipSource(project: asset, worker: worker)
        let graph = BehaviorGraphInstance(
            graph: asset.behavior, in: asset.objectGraph,
            skeleton: BehaviorSkeleton(asset.skeleton, rootBoneIndex: -1),
            clips: clips,
            objects: SharedBehaviorObjectSource(graph: asset.objectGraph)
        )
        graph.references = InstallBehaviorReferenceSource(
            fileSystem: files, pathsByName: loaded.referencePaths
        )
        graph.characterProperties = asset.characterProperties
        graph.activate()
        graph.prefetchReachableClips()
        return Motion(
            animation: SkinnedPosePlayback(skeleton: asset.skeleton, models: [model]),
            graph: graph, clips: clips
        )
    }

    /// How many bones the last frame posed.
    public var posedBoneCount: Int {
        motion?.animation.lastUpdatedBoneCount ?? 0
    }

    /// Whether the graph's page flip is still running; turns wait for it.
    public var isFlipping: Bool {
        motion?.graph.variable(named: "bPageFlipping")?.realValue ?? 0 != 0
    }

    /// The middle of the posed bones' box, in model space, so the centring follows the
    /// open pose; the bind-pose box centre before the graph poses the book.
    public var posedCentre: SIMD3<Float> {
        guard
            let bones = motion?.animation.animatedBoneMatrices,
            !bones.isEmpty else { return centre }
        let points = bones.map { SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z) }
        let low = points.reduce(SIMD3(repeating: Float.infinity)) { simd_min($0, $1) }
        let high = points.reduce(SIMD3(repeating: -Float.infinity)) { simd_max($0, $1) }
        return (low + high) / 2
    }

    /// The graph's innermost active state, for the readout.
    public var stateName: String? {
        motion?.graph.activeStates.last?.stateName
    }

    /// Sends a graph event, such as `Open` or `PageForward`. False when the graph lacks it.
    @discardableResult
    public func send(_ event: String) -> Bool {
        motion?.graph.raiseEvent(named: event) ?? false
    }

    /// Steps the graph and hands its pose to the meshes.
    public func step(deltaTime: Float) {
        guard let motion else { return }
        motion.clips.drain()
        let result = motion.graph.update(deltaTime: max(0, deltaTime))
        if !result.bones.isEmpty {
            motion.animation.pose.publish(result.bones)
        }
    }

    /// Moves the book. Its draw groups rebuild only on a real move.
    public func place(_ wanted: float4x4) {
        guard wanted != transform else { return }
        transform = wanted
        render = RenderScene(instances: [Self.placement(model, at: wanted)])
    }

    /// Never culled, never casting a shadow: the book stands apart from the world.
    private static func placement(_ model: RenderModel, at transform: float4x4) -> RenderPlacement {
        RenderPlacement(model: model, transform: transform, castsShadows: false)
    }
}

extension BookModelRig: RenderRig {
    public func publishAnimation(enabled: Bool) -> Int {
        guard let animation = motion?.animation else { return 0 }
        return enabled ? animation.update(at: 0) : animation.resetToBindPose()
    }
}
