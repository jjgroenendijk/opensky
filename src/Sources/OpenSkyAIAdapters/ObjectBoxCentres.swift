// The centre of the object box a model carries in its `BBX` extra data
// (docs/skyrim/formats/nif-extra-data.md#what-uses-the-rest).

import OpenSkyFormatsMesh
import OpenSkyGameData
import simd

/// Reads each model once, off the main actor.
final class ObjectBoxCentres {
    var loader: AssetLoader<String, SIMD3<Float>>?

    /// The loader of the session's files.
    func start(files: (any GameFileSource)?) {
        guard loader == nil, let files else { return }
        loader = AssetLoader { try Self.centre(ofMeshAt: $0, in: files) }
    }

    nonisolated static func centre(
        ofMeshAt path: String, in files: any GameFileSource
    ) throws -> SIMD3<Float> {
        guard let centre = try NIFFile(data: files.contents(forPath: path)).boundCentre else {
            throw AssetLoadFailure(reason: "\(path) has no BBX bound")
        }
        return centre
    }

    /// Nil until the model has loaded, and for a model without the box.
    func centre(ofModel path: String) -> SIMD3<Float>? {
        guard let loader else { return nil }
        let key = ActorResourcePath.meshPath(path)
        loader.prefetch(key)
        loader.drain()
        return loader.value(for: key)
    }
}
