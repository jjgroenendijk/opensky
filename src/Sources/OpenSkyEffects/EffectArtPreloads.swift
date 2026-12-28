// The art of spells that a script asked to load early. Each spell is counted, and its models
// load in the background (docs/skyrim/scripting/papyrus-spell-natives.md#preload).

import Metal
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyRendering

public final class EffectArtPreloads {
    private struct Hold {
        var count = 0
        let paths: [String]
    }

    private let loader: AssetLoader<String, PreparedModel>
    private var holds: [ReferenceKey: Hold] = [:]

    public init(worker: any AssetLoadWorking<String, PreparedModel>) {
        loader = AssetLoader(worker: worker)
    }

    /// Loads for `meshes`, on the queue of the loads nothing waits for.
    convenience init(meshes: MeshLibrary) {
        let fileSystem = meshes.fileSystem
        let device = meshes.device
        self.init(worker: SerialAssetLoadWorker(queue: AssetLoadQueue.background) { path in
            try PreparedModel(path: path, fileSystem: fileSystem, device: device)
        })
    }

    /// How often `spell` is held.
    public func count(of spell: ReferenceKey) -> Int {
        holds[spell]?.count ?? 0
    }

    /// Counts one more hold of `spell`, and starts the loads of those of its models that
    /// `meshes` does not have.
    func hold(_ paths: [String], for spell: ReferenceKey, in meshes: MeshLibrary?) {
        guard !paths.isEmpty else { return }
        holds[spell, default: Hold(paths: paths)].count += 1
        for path in paths where meshes?.isLoaded(path: path) != true {
            loader.prefetch(path)
        }
    }

    /// The last release drops the loads that no other spell holds.
    func release(_ spell: ReferenceKey) {
        guard var hold = holds[spell] else { return }
        hold.count -= 1
        let isLast = hold.count < 1
        holds[spell] = isLast ? nil : hold
    }

    /// Hands the finished models that a spell still holds to `meshes`.
    func deliver(to meshes: MeshLibrary?) {
        for path in loader.drain() {
            defer { loader.evict { $0 == path } }
            guard
                let meshes, holds.values.contains(where: { $0.paths.contains(path) }),
                case let .ready(model) = loader.state(of: path) else { continue }
            meshes.adopt(model)
        }
    }
}
