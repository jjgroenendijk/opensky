// The install-backed `BehaviorClipSource`. The app and the real-data tests
// share it, so what the app plays and what the tests check cannot differ.
// Read-only external input: nothing it touches enters the repository.

import Foundation
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyGameData

/// Loads clips on demand, so only the clips a graph reaches are read, and frees the ones
/// nothing holds (docs/skyrim/animation/clip-loading.md). With a worker, reads run off the
/// main actor.
nonisolated public final class InstallBehaviorClipSource: BehaviorClipSource {
    /// Where clips live in the archives. The player graph names its animations
    /// relative to this folder.
    public static let animationPrefix = "meshes\\actors\\character\\animations\\"

    private enum Loading {
        case immediate(any GameFileSource)
        case worker(any AssetLoadWorking<String, SplineBehaviorClip>)
    }

    private let loading: Loading
    /// Lowercased file name -> archive path, for every clip the character lists. A later
    /// entry with the same file name wins, as in the game.
    private let pathsByName: [String: String]
    /// Lowercased names a graph asked for that the list does not hold. The game plays
    /// nothing for them either (docs/skyrim/animation/behavior-clips.md).
    public private(set) var unlistedNames: Set<String> = []
    private var holds: [String: BehaviorClipHold] = [:]
    /// The clips nothing held at the last clean-up; the next one frees them.
    private var waitingForRelease: Set<String> = []
    private var drainsSinceCleanUp = 0
    /// How urgent each loading clip is that nothing plays yet.
    private var askedAhead: [String: AssetLoadPriority] = [:]
    private var projectClips = BehaviorClipSet()
    /// The game cleans up clips in one frame of seven.
    static let drainsPerCleanUp = 7
    /// The file names in memory, sorted.
    var loadedNames: [String] {
        holds.filter { $0.value.clip != nil }.map(\.key).sorted()
    }

    public private(set) var loadedCount = 0
    public private(set) var missCount = 0

    /// Reads each clip inside the request, on the caller's thread.
    public convenience init(fileSystem: any GameFileSource, paths: [String]) {
        self.init(loading: .immediate(fileSystem), paths: paths)
    }

    /// Reads clips on `worker`; a requested clip arrives at a later `drain()`.
    public convenience init(
        paths: [String],
        worker: any AssetLoadWorking<String, SplineBehaviorClip>
    ) {
        self.init(loading: .worker(worker), paths: paths)
    }

    /// The clips of a decoded project, on `worker`.
    public convenience init(
        project: BehaviorProjectAsset, worker: any AssetLoadWorking<String, SplineBehaviorClip>
    ) {
        self.init(paths: project.clipPaths, worker: worker)
    }

    /// The clips of a project that is not an actor's: the listed ones, and those its graph
    /// names without a list entry, which stay loaded with the project.
    public convenience init(
        objectProject project: BehaviorProjectAsset,
        worker: any AssetLoadWorking<String, SplineBehaviorClip>
    ) {
        let unlisted = project.unlistedClipPaths
        self.init(paths: project.clipPaths + unlisted, worker: worker)
        projectClips = BehaviorClipSet(unlisted.map {
            hold(named: $0, bindingIndex: -1, priority: .prefetch)
        })
    }

    /// The clips the character file of one actor folder's file set lists, read on the
    /// caller's thread.
    public convenience init(fileSystem: any GameFileSource, files: BehaviorFileSet) {
        self.init(
            fileSystem: fileSystem,
            paths: BehaviorGapSweep.listedClipPaths(of: files, in: fileSystem)
        )
    }

    /// Indexes every archived character animation, which is the path list the
    /// running player graph needs when nothing narrower is supplied.
    convenience init(fileSystem: any GameFileSource) {
        self.init(
            fileSystem: fileSystem,
            paths: Self.animationPaths(in: fileSystem)
        )
    }

    private init(loading: Loading, paths: [String]) {
        self.loading = loading
        var byName: [String: String] = [:]
        for path in paths {
            byName[Self.key(path)] = path
        }
        pathsByName = byName
    }

    /// Every archived clip in `folder`, by archive path.
    public static func animationPaths(
        in fileSystem: any GameFileSource,
        folder: String = animationPrefix
    ) -> [String] {
        BehaviorProjectAsset.clipPaths(fileSystem.archiveEntries().map(\.path), in: folder)
    }

    /// The `animations` folder beside a graph's `behaviors` folder. Clips are keyed by file
    /// name, and the first-person set reuses the third-person names, so each graph needs
    /// its own folder.
    public static func animationFolder(forBehaviorPath path: String) -> String {
        let components = path.split(separator: "\\", omittingEmptySubsequences: false)
        guard components.count > 2 else { return animationPrefix }
        return components.dropLast(2).joined(separator: "\\") + "\\animations\\"
    }

    /// The read a worker runs: one archive path to one decoded clip.
    public static func load(
        fileSystem: any GameFileSource
    ) -> @Sendable (String) throws -> SplineBehaviorClip {
        { path in
            // A tagfile set names its clips `.hkx` too.
            let tagfile = path.hasSuffix(".hkx") ? String(path.dropLast(4)) + ".hkt" : path
            let data = try attempt { try fileSystem.contents(forPath: path) }
                ?? fileSystem.contents(forPath: tagfile)
            guard let clip = decode(data) else {
                throw AssetLoadFailure(reason: "no usable clip in \(path)")
            }
            return clip
        }
    }

    public func clip(named name: String?, bindingIndex: Int) -> (any BehaviorClip)? {
        guard let name else { return nil }
        let key = Self.key(name)
        waitingForRelease.remove(key)
        let hold = holds[key] ?? hold(named: name, bindingIndex: bindingIndex, priority: .needed)
        return hold.clip
    }

    public func clipNow(named name: String?, bindingIndex: Int) -> (any BehaviorClip)? {
        let hold = hold(named: name, bindingIndex: bindingIndex, priority: .needed)
        if
            hold.isLoading, case let .worker(worker) = loading, let name,
            let path = pathsByName[Self.key(name)]
        {
            finish(attempt { try worker.loadNow(path) }.flatMap(\.self), Self.key(name))
        }
        return hold.clip
    }

    public func isLoading(named name: String?, bindingIndex _: Int) -> Bool {
        name.map { holds[Self.key($0)]?.isLoading ?? false } ?? false
    }

    public func hold(
        named name: String?, bindingIndex _: Int, priority: AssetLoadPriority
    ) -> BehaviorClipHold {
        guard let name else { return BehaviorClipHold(.missing) }
        let key = Self.key(name)
        waitingForRelease.remove(key)
        // The first new holder looks for a missing file again.
        if holds[key]?.isMissing == true, isUnheld(key) {
            holds[key] = nil
        }
        if let hold = holds[key] {
            if hold.isLoading, let asked = askedAhead[key], priority.order < asked.order {
                submit(key, priority: priority)
            }
            return hold
        }
        guard pathsByName[key] != nil else {
            if unlistedNames.insert(key).inserted {
                missCount += 1
            }
            return BehaviorClipHold(.missing)
        }
        let hold = BehaviorClipHold(.loading)
        holds[key] = hold
        submit(key, priority: priority)
        return hold
    }

    private func submit(_ key: String, priority: AssetLoadPriority) {
        guard let path = pathsByName[key] else { return }
        askedAhead[key] = priority == .needed ? nil : priority
        switch loading {
        case let .immediate(fileSystem):
            finish(attempt { try fileSystem.contents(forPath: path) }.flatMap(Self.decode), key)
        case let .worker(worker):
            worker.submit(path, priority: priority)
        }
    }

    /// Moves finished worker loads in and frees the clips nothing holds, in the second
    /// clean-up that finds them so. Returns how many loads arrived. Runs once per frame.
    @discardableResult
    public func drain() -> Int {
        drainsSinceCleanUp += 1
        if drainsSinceCleanUp == Self.drainsPerCleanUp {
            drainsSinceCleanUp = 0
            cleanUp()
        }
        guard case let .worker(worker) = loading else { return 0 }
        let finished = worker.takeFinished()
        for completion in finished {
            finish(attempt { try completion.result.get() }, Self.key(completion.key))
        }
        return finished.count
    }

    private func cleanUp() {
        // An array, because a view of the dictionary would hold every clip itself.
        let names = Array(holds.keys)
        let unheld = Set(names.filter { holds[$0]?.isLoading == false && isUnheld($0) })
        let released = unheld.intersection(waitingForRelease)
        for key in released {
            holds[key] = nil
        }
        waitingForRelease = unheld.subtracting(released)
    }

    /// Whether only this source still refers to the clip.
    private func isUnheld(_ key: String) -> Bool {
        guard var hold = holds.removeValue(forKey: key) else { return true }
        defer { holds[key] = hold }
        return isKnownUniquelyReferenced(&hold)
    }

    private func finish(_ clip: SplineBehaviorClip?, _ key: String) {
        askedAhead[key] = nil
        // A clip that moved up loads twice; the first one counts.
        guard let hold = holds[key], hold.isLoading else { return }
        if let clip {
            hold.state = .loaded(clip)
            loadedCount += 1
        } else {
            hold.state = .missing
            missCount += 1
        }
    }

    /// The lowercased file name, the spelling both a generator and a path reduce to.
    public static func key(_ name: String) -> String {
        (name.split(separator: "\\").last.map(String.init) ?? name).lowercased()
    }

    private static func decode(_ data: Data) -> SplineBehaviorClip? {
        guard
            let graph = attempt({ try HKXObjectGraph.decode(data) }),
            let binding = attempt({ try HKAAnimationBinding.bindings(in: graph) })?.first,
            let animations = attempt({ try HKASplineCompressedAnimation.animations(in: graph) })
        else {
            return nil
        }
        let animation = animations.first {
            binding.animationTarget == HKXPointerTarget(
                sectionIndex: $0.objectSectionIndex, dataOffset: $0.objectDataOffset
            )
        } ?? animations.first
        guard
            let animation,
            attempt({ try binding.boneIndices(transformTrackCount: animation.transformTrackCount) })
            != nil
        else {
            return nil
        }
        let frame = graph.objects(ofClass: HKADefaultAnimatedReferenceFrame.className).first
            .flatMap {
                HKADefaultAnimatedReferenceFrame.decode(
                    at: HKXPointerTarget(sectionIndex: $0.sectionIndex, dataOffset: $0.dataOffset),
                    in: graph
                )
            }
        return SplineBehaviorClip(animation: animation, binding: binding, referenceFrame: frame)
    }
}
