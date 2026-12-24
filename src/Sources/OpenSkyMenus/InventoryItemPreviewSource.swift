// Loads preview models off the main actor and keeps the last few built.
// See docs/skyrim/ui/item-preview.md.

@preconcurrency @unsafe import Metal
import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import OpenSkyGameData
public import OpenSkyRendering
import OpenSkyRenderResources
import simd

/// A still model in the interface scene, which the renderer draws as it draws the 3D book.
public final class ItemModelRig: RenderRig {
    private let model: RenderModel
    let body: ItemPreviewBody
    public private(set) var render: RenderScene
    private var transform = matrix_identity_float4x4

    init(model: RenderModel, body: ItemPreviewBody) {
        self.model = model
        self.body = body
        render = Self.scene(model, at: transform)
    }

    /// Moves the model. Its draw groups rebuild only on a real move.
    func place(_ wanted: float4x4) {
        guard wanted != transform else { return }
        transform = wanted
        render = Self.scene(model, at: wanted)
    }

    /// The model has no animation of its own.
    public func publishAnimation(enabled _: Bool) -> Int {
        0
    }

    private static func scene(_ model: RenderModel, at transform: float4x4) -> RenderScene {
        RenderScene(instances: [
            RenderPlacement(model: model, transform: transform, castsShadows: false)
        ])
    }
}

/// Loads preview models off the main actor and keeps the last few built.
final class InventoryItemPreviewSource {
    nonisolated private struct LoadedItem: Sendable {
        let model: Model
        let body: ItemPreviewBody
    }

    private let loader: AssetLoader<String, LoadedItem>
    private let files: any GameFileSource
    private var textures: TextureLibrary?
    private var built: [(path: String, rig: ItemModelRig)] = []
    private(set) var failures: [String: String] = [:]

    /// `immediate` loads inside the request, for tests and tools.
    init(files: any GameFileSource, immediate: Bool = false) {
        let load: @Sendable (String) throws -> LoadedItem = { path in
            let file = try NIFFile(data: files.contents(forPath: path))
            let (model, sphere) = try file.boundedModel()
            return LoadedItem(model: model, body: ItemPreviewBody(
                sphere: sphere ?? BoundingSphere(center: .zero, radius: 0),
                marker: file.inventoryMarker
            ))
        }
        loader = immediate
            ? AssetLoader(worker: ImmediateAssetLoadWorker(load: load))
            : AssetLoader(load: load)
        self.files = files
    }

    /// The model at `path`, or nil while it loads and after a failure.
    func rig(_ path: String, device: any MTLDevice) -> ItemModelRig? {
        if let entry = built.first(where: { $0.path == path }) {
            return entry.rig
        }
        guard failures[path] == nil else { return nil }
        loader.prefetch(path)
        loader.drain()
        switch loader.state(of: path) {
        case .loading:
            return nil
        case let .failed(error):
            failures[path] = error.reason
            return nil
        case let .ready(item):
            do {
                return try build(item, path: path, device: device)
            } catch {
                failures[path] = String(describing: error)
                return nil
            }
        }
    }

    private func build(
        _ item: LoadedItem, path: String, device: any MTLDevice
    ) throws -> ItemModelRig {
        let library = try textures ?? TextureLibrary(fileSystem: files, device: device)
        textures = library
        let model = try RenderModel(
            device: device, model: item.model, textureProvider: library.provider
        ).posableCopy(device: device)
        let rig = ItemModelRig(model: model, body: item.body)
        built.append((path, rig))
        built = built.suffix(InventoryItemPreview.keptModels)
        return rig
    }
}
