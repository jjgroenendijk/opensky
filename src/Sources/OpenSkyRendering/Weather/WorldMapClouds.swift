// The cloud model over the world map. It loads off the main actor when the player enters a
// worldspace and draws only while the world map does (docs/skyrim/ui/world-map.md#map-clouds).

@preconcurrency @unsafe public import Metal
import OpenSkyFormatsCore
import OpenSkyFormatsMesh
public import OpenSkyGameData
import OpenSkyRenderCore
import OpenSkyRenderResources
import simd

public final class WorldMapClouds {
    private let loader: AssetLoader<String, RenderModel>
    /// The model asked for, relative to `meshes\`.
    public private(set) var path: String?
    private(set) var scene: RenderScene?
    public private(set) var failure: String?

    /// `immediate` loads inside the request, for offscreen frames and tests.
    public init(
        fileSystem: any GameFileSource, device: any MTLDevice, immediate: Bool = false
    ) {
        let load: @Sendable (String) throws -> RenderModel = { path in
            let textures = try TextureLibrary(fileSystem: fileSystem, device: device)
            let model = try NIFFile(data: fileSystem.contents(forPath: path)).model()
            return try RenderModel(
                device: device, model: model, textureProvider: textures.provider
            )
        }
        loader = immediate
            ? AssetLoader(worker: ImmediateAssetLoadWorker(load: load))
            : AssetLoader(load: load)
    }

    public var isLoaded: Bool {
        scene != nil
    }

    /// Holds the model at `wanted` and drops any other one. Returns the GPU allocations
    /// that joined and those that left.
    func prepare(
        _ wanted: String?
    ) -> (added: [any MTLAllocation], retired: [any MTLAllocation]) {
        var retired: [any MTLAllocation] = []
        if wanted != path {
            retired = scene?.residencyAllocations ?? []
            (path, scene, failure) = (wanted, nil, nil)
        }
        guard scene == nil, failure == nil, let path else { return ([], retired) }
        guard let key = SkyCelestial.meshKey(path) else {
            failure = "\(path): not a file path"
            return ([], retired)
        }
        // The first drain takes a finished load; the second one an immediate load.
        loader.drain()
        loader.prefetch(key)
        loader.drain()
        // The scene keeps the model, so the loader can forget it.
        defer { loader.evict { _ in true } }
        switch loader.state(of: key) {
        case .loading:
            return ([], retired)
        case let .failed(error):
            failure = "\(path): \(error)"
            return ([], retired)
        case let .ready(model):
            let loaded = RenderScene(instances: [Self.placement(of: model)])
            scene = loaded
            return (loaded.residencyAllocations, retired)
        }
    }

    /// At the world origin. Without bounds it is never culled or faded by distance.
    private static func placement(of model: RenderModel) -> RenderPlacement {
        RenderPlacement(
            model: model, transform: matrix_identity_float4x4,
            castsShadows: false, receivesPointLights: false, receivesShadows: false, layer: .sky
        )
    }
}

/// The time of the map cloud models' own animations: real time, because the open map pauses
/// the world. It belongs to no model, runs while the map is closed, and stops only while the
/// local map shows.
nonisolated struct WorldMapCloudClock {
    private var clock = FrameSimClock(maxDelta: .infinity)
    private(set) var seconds: Double = 0

    mutating func advance(to now: Double, localMapShows: Bool) {
        seconds += Double(clock.advance(to: now, paused: localMapShows))
    }
}

extension Renderer {
    /// The cloud model over the world map; nil draws none.
    public var worldMapClouds: WorldMapClouds? {
        get { effects.worldMapClouds }
        set { effects.worldMapClouds = newValue }
    }

    /// Asks for this frame's cloud model and takes a finished load in.
    func prepareWorldMapClouds() {
        guard let worldMapClouds else { return }
        let change = worldMapClouds.prepare(frameInput.worldMapCloudModel)
        retireAllocations(change.retired)
        guard !change.added.isEmpty else { return }
        residencySet.addAllocations(change.added)
        residencySet.commit()
        attempt {
            try growRings(
                drawCount: scene.drawCount + rigDrawCount + effects.scene.drawCount,
                instanceCount: scene.instanceCount + rigInstanceCount
                    + effects.scene.instanceCount
            )
        }
    }

    /// The time the clouds' animations are at.
    public var worldMapCloudSeconds: Double {
        effects.worldMapCloudClock.seconds
    }

    func advanceWorldMapCloudClock() {
        effects.worldMapCloudClock.advance(
            to: wallClock.now, localMapShows: frameInput.localMapLook != nil
        )
    }

    /// The clouds while the world map draws.
    var drawnWorldMapClouds: RenderScene? {
        frameInput.showsWorldMapSky ? worldMapClouds?.scene : nil
    }

    /// The time a group's material animations are at. The clouds, the only groups of the
    /// sky layer, and the loading cover's scene run on clocks of their own.
    func materialTime(of group: DrawGroup) -> Float {
        switch group.layer {
        case .sky: Float(worldMapCloudSeconds)
        case .loadingCover: effects.loadingCoverSeconds
        default: animationTime
        }
    }
}
