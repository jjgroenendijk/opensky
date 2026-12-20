// The shared off-main loader for actor animation clips during play: idles, gaits,
// and combat reactions. See docs/opensky/decisions/concurrency.md.

import OpenSkyFormatsAnimation
public import OpenSkyGameData
public import OpenSkyWorldInterface

/// One clip retargeted to one skeleton. The clip is the first of `animationPaths` that
/// exists, because creatures name the same clip differently.
nonisolated public struct ActorClipKey: Hashable, Sendable {
    public let skeletonMeshPath: String
    public let animationPaths: [String]

    public init(skeletonMeshPath: String, animationPath: String) {
        self.init(skeletonMeshPath: skeletonMeshPath, animationPaths: [animationPath])
    }

    public init(skeletonMeshPath: String, animationPaths: [String]) {
        self.skeletonMeshPath = skeletonMeshPath
        self.animationPaths = animationPaths
    }
}

public typealias ActorClipLoader = AssetLoader<ActorClipKey, ActorAnimationClip>

extension AssetLoader where Key == ActorClipKey, Value == ActorAnimationClip {
    /// Reads and decodes clips from `files` on the shared play-time queue.
    public static func clips(files: any GameFileSource) -> ActorClipLoader {
        ActorClipLoader(worker: SerialAssetLoadWorker(load: load(files: files)))
    }

    /// The decode a worker runs, also for a test's immediate worker.
    nonisolated public static func load(
        files: any GameFileSource
    ) -> @Sendable (ActorClipKey) throws -> ActorAnimationClip {
        { key in
            try ActorAnimationClipLoader.clip(
                skeletonMeshPath: key.skeletonMeshPath,
                animationPaths: key.animationPaths,
                exists: files.exists,
                readHKX: { try HKXFile(data: files.contents(forPath: $0)) }
            )
        }
    }
}
