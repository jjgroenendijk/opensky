// Loads and releases of clip files, and a clip that plays without its animation. The rules are
// in docs/skyrim/animation/clip-loading.md.

import Foundation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import OpenSkyGameData
import Synchronization
import Testing

/// A table source whose named clips report loading until `arrive` is called.
nonisolated private final class LoadingClipSource: BehaviorClipSource {
    private let table: BehaviorClipTable
    private(set) var loading: Set<String>
    private(set) var askedAhead: [String] = []

    init(table: BehaviorClipTable, loading: Set<String>) {
        self.table = table
        self.loading = loading
    }

    func arrive(_ name: String) {
        loading.remove(name)
    }

    func clip(named name: String?, bindingIndex: Int) -> (any BehaviorClip)? {
        if let name, loading.contains(name) {
            return nil
        }
        return table.clip(named: name, bindingIndex: bindingIndex)
    }

    func isLoading(named name: String?, bindingIndex _: Int) -> Bool {
        name.map(loading.contains) ?? false
    }

    func hold(
        named name: String?,
        bindingIndex: Int,
        priority: AssetLoadPriority
    ) -> BehaviorClipHold {
        if priority != .needed, let name {
            askedAhead.append(name)
        }
        if let clip = clip(named: name, bindingIndex: bindingIndex) {
            return BehaviorClipHold(.loaded(clip))
        }
        return BehaviorClipHold(
            isLoading(named: name, bindingIndex: bindingIndex) ? .loading : .missing
        )
    }
}

/// Loads nothing and keeps what was asked for.
nonisolated private final class AskedClipWorker: AssetLoadWorking {
    private let asked = Mutex([AssetLoadPriority]())

    var priorities: [AssetLoadPriority] {
        asked.withLock { $0 }
    }

    func submit(_: String, priority: AssetLoadPriority) {
        asked.withLock { $0.append(priority) }
    }

    func takeFinished() -> [AssetLoadCompletion<String, SplineBehaviorClip>] {
        []
    }
}

/// Answers every name with one hold, which the test loads.
nonisolated private struct OneHoldClipSource: BehaviorClipSource {
    let hold: BehaviorClipHold

    func clip(named _: String?, bindingIndex _: Int) -> (any BehaviorClip)? {
        hold.clip
    }

    func isLoading(named _: String?, bindingIndex _: Int) -> Bool {
        hold.isLoading
    }

    func hold(
        named _: String?,
        bindingIndex _: Int,
        priority _: AssetLoadPriority
    ) -> BehaviorClipHold {
        hold
    }
}

/// Bone 1 sits at 0 in state "Left" and at 10 in state "Right"; event 0 moves
/// the machine from Left to Right.
private func twoStateGraph(clips: any BehaviorClipSource) -> BehaviorGraphInstance {
    var table = BehaviorObjectTable()
    let left = table.add(
        BehaviorFixture.clipGenerator("left", animationName: "left"), at: 0x100
    )
    let right = table.add(
        BehaviorFixture.clipGenerator("right", animationName: "right"), at: 0x110
    )
    let transitions = table.add(
        BehaviorStateMachineFixture.transitions([
            BehaviorTransitionSpec(eventId: 0, toStateId: 1)
        ]),
        at: 0x200
    )
    let leftState = table.add(
        BehaviorStateMachineFixture.stateInfo(
            BehaviorStateSpec(stateId: 0, name: "Left", generator: left, transitions: transitions)
        ),
        at: 0x400
    )
    let rightState = table.add(
        BehaviorStateMachineFixture.stateInfo(
            BehaviorStateSpec(stateId: 1, name: "Right", generator: right)
        ),
        at: 0x410
    )
    let root = table.add(
        BehaviorStateMachineFixture.machine("machine", states: [leftState, rightState]),
        at: 0x500
    )
    return BehaviorFixture.instance(
        root: root,
        table: table,
        data: BehaviorFixture.graphData(events: ["go"]),
        clips: clips
    )
}

struct BehaviorClipLoadingTests {
    private static let step: Float = 0.1

    /// A clip on its way moves up only for a more urgent holder.
    @Test func aMoreUrgentHolderMovesAClipUp() {
        let worker = AskedClipWorker()
        let source = InstallBehaviorClipSource(paths: ["meshes\\a\\walk.hkx"], worker: worker)
        var holds: [BehaviorClipHold] = []
        for rank in [5, 7, 1, 1] {
            holds.append(source.hold(
                named: "walk.hkx", bindingIndex: -1, priority: .ahead(rank: rank)
            ))
        }
        holds.append(source.hold(named: "walk.hkx", bindingIndex: -1, priority: .needed))
        holds.append(source.hold(named: "walk.hkx", bindingIndex: -1, priority: .needed))
        #expect(holds.map(\.isLoading) == Array(repeating: true, count: 6))
        #expect(worker.priorities == [.ahead(rank: 5), .ahead(rank: 1), .needed])
    }

    /// No bone is written while the clip loads, so the bones rest at the reference pose.
    @Test func aStateWhoseClipIsLoadingWritesNoBones() {
        let clips = LoadingClipSource(
            table: BehaviorFixture.staticClipPair(left: 3, right: 10), loading: ["right"]
        )
        let graph = twoStateGraph(clips: clips)
        #expect(graph.update(deltaTime: Self.step).bones[1].translation.x == 3)
        graph.raiseEvent(named: "go")
        let waiting = graph.update(deltaTime: Self.step)
        #expect(waiting.bones[1] == graph.skeleton.referencePose[1])
        #expect(waiting.unset.contains(1))
        #expect(waiting.rootMotion == .identity)
        #expect(graph.isWaitingForClip)
        #expect(graph.activeStates.map(\.stateName) == ["Right"])
        #expect(graph.tally.unresolvedClipTotal == 0)
        clips.arrive("right")
        #expect(graph.update(deltaTime: Self.step).bones[1].translation.x == 10)
        #expect(!graph.isWaitingForClip)
    }

    @Test func aGraphStartsWhenItsStartClipsAreLoaded() {
        let hold = BehaviorClipHold(.loading)
        let graph = twoStateGraph(clips: OneHoldClipSource(hold: hold))
        graph.holdStartClips()
        graph.raiseEvent(named: "go")
        #expect(graph.update(deltaTime: Self.step).bones.isEmpty)
        #expect(graph.isWaitingForClip)
        #expect(graph.activeStates.isEmpty)
        #expect(graph.handledEvent(named: "go") == nil)
        hold.state = .loaded(BehaviorStaticClip(samples: []))
        graph.update(deltaTime: Self.step)
        #expect(!graph.isWaitingForClip)
        #expect(graph.activeStates.map(\.stateName) == ["Right"], "the event waited too")
    }

    /// An event counts as handled only when a transition starts on it, which the caller
    /// learns once the graph has updated.
    @Test func anEventIsHandledOnlyWhenATransitionStartsOnIt() {
        let clips = LoadingClipSource(
            table: BehaviorFixture.staticClipPair(left: 3, right: 10), loading: []
        )
        let graph = twoStateGraph(clips: clips)
        graph.update(deltaTime: Self.step)
        graph.raiseEvent(named: "go")
        #expect(graph.handledEvent(named: "go") == nil)
        graph.update(deltaTime: Self.step)
        #expect(graph.handledEvent(named: "go") == true)
        graph.raiseEvent(named: "go")
        graph.update(deltaTime: Self.step)
        #expect(graph.handledEvent(named: "go") == false)
    }

    @Test func onlyTheStartStateClipsLoadAhead() {
        let clips = LoadingClipSource(
            table: BehaviorFixture.staticClipPair(left: 0, right: 10), loading: []
        )
        let graph = twoStateGraph(clips: clips)
        #expect(graph.holdStartClips() == ["left"])
        #expect(clips.askedAhead == ["left"])
    }

    @Test func theInstallSourceLoadsOnItsWorkerAndArrivesAtTheDrain() throws {
        let clip = try BehaviorFixture.splineClip()
        let source = InstallBehaviorClipSource(
            paths: ["meshes\\actors\\character\\animations\\walk.hkx"],
            worker: ImmediateAssetLoadWorker<String, SplineBehaviorClip> { _ in clip }
        )
        #expect(source.clip(named: "Walk.hkx", bindingIndex: -1) == nil)
        #expect(source.isLoading(named: "Walk.hkx", bindingIndex: -1))
        #expect(source.drain() == 1)
        #expect(!source.isLoading(named: "Walk.hkx", bindingIndex: -1))
        #expect(source.clip(named: "Walk.hkx", bindingIndex: -1)?.duration == clip.duration)
        #expect(source.loadedCount == 1)
    }

    /// A rule that cannot wait reads the clip itself, and the worker's own answer comes too late.
    @Test func aClipThatIsNeededNowIsReadAtOnce() throws {
        let clip = try BehaviorFixture.splineClip()
        let source = InstallBehaviorClipSource(
            paths: ["meshes\\actors\\character\\animations\\kill.hkx"],
            worker: SerialAssetLoadWorker<String, SplineBehaviorClip> { _ in clip }
        )
        #expect(source.clipNow(named: "Kill.hkx", bindingIndex: -1)?.duration == clip.duration)
        #expect(!source.isLoading(named: "Kill.hkx", bindingIndex: -1))
        #expect(source.clipNow(named: "missing.hkx", bindingIndex: -1) == nil)
        #expect(source.loadedCount == 1)
    }

    @Test func aFailedInstallLoadIsAMissAndIsNotRequestedAgain() {
        let source = InstallBehaviorClipSource(
            paths: ["meshes\\actors\\character\\animations\\walk.hkx"],
            worker: ImmediateAssetLoadWorker<String, SplineBehaviorClip> { path in
                throw PlayerClipTestError.unreadable(path)
            }
        )
        _ = source.clip(named: "walk.hkx", bindingIndex: -1)
        source.drain()
        #expect(source.clip(named: "walk.hkx", bindingIndex: -1) == nil)
        #expect(!source.isLoading(named: "walk.hkx", bindingIndex: -1))
        #expect(source.missCount == 1)
    }

    @Test func aPrefetchedInstallClipIsReadyWithoutANeededRequest() throws {
        let clip = try BehaviorFixture.splineClip()
        let source = InstallBehaviorClipSource(
            paths: ["meshes\\actors\\character\\animations\\idle.hkx"],
            worker: ImmediateAssetLoadWorker<String, SplineBehaviorClip> { _ in clip }
        )
        let hold = source.hold(named: "idle.hkx", bindingIndex: -1, priority: .prefetch)
        #expect(hold.isLoading)
        source.drain()
        #expect(hold.clip != nil)
        #expect(source.clip(named: "idle.hkx", bindingIndex: -1) != nil)
    }

    @Test func theInstallSourceLoadsAnyNumberOfClips() throws {
        let names = (0 ..< 600).map { "clip\($0)" }
        let source = try Self.source(names: names)
        let holds = names.map {
            source.hold(named: $0 + ".hkx", bindingIndex: -1, priority: .prefetch)
        }
        source.drain()
        #expect(BehaviorClipSet(holds).isReady)
        #expect(holds.allSatisfy { $0.clip != nil })
        #expect(source.missCount == 0)
    }

    @Test func aClipGoesAtTheSecondCleanUpAfterItsLastHolder() throws {
        let source = try Self.source(names: ["a", "b"])
        var hold: BehaviorClipHold? = source.hold(
            named: "a.hkx",
            bindingIndex: -1,
            priority: .needed
        )
        let kept = source.hold(named: "b.hkx", bindingIndex: -1, priority: .needed)
        Self.drain(source, times: 3 * InstallBehaviorClipSource.drainsPerCleanUp)
        #expect(hold?.clip != nil)
        hold = nil
        Self.drain(source, times: InstallBehaviorClipSource.drainsPerCleanUp)
        #expect(source.loadedNames == ["a.hkx", "b.hkx"])
        Self.drain(source, times: InstallBehaviorClipSource.drainsPerCleanUp)
        #expect(source.loadedNames == ["b.hkx"])
        #expect(kept.clip != nil)
    }

    @Test func aClipWantedAgainBeforeItGoesNeedsNoLoad() throws {
        let source = try Self.source(names: ["a"])
        _ = source.hold(named: "a.hkx", bindingIndex: -1, priority: .needed)
        Self.drain(source, times: InstallBehaviorClipSource.drainsPerCleanUp)
        let again = source.hold(named: "a.hkx", bindingIndex: -1, priority: .needed)
        Self.drain(source, times: 2 * InstallBehaviorClipSource.drainsPerCleanUp)
        #expect(again.clip != nil)
        #expect(source.loadedCount == 1)
    }

    @Test func aMissingFileIsLookedUpAgainByTheNextHolder() throws {
        let source = try Self.source(names: ["a"], failing: ["a"])
        var hold: BehaviorClipHold? = source.hold(
            named: "a.hkx",
            bindingIndex: -1,
            priority: .needed
        )
        source.drain()
        #expect(hold?.isMissing == true)
        #expect(source.hold(named: "a.hkx", bindingIndex: -1, priority: .needed).isMissing)
        #expect(source.missCount == 1)
        hold = nil
        #expect(source.hold(named: "a.hkx", bindingIndex: -1, priority: .needed).isLoading)
        source.drain()
        #expect(source.missCount == 2)
    }

    /// A generator holds its clip until it deactivates.
    @Test func aGraphLetsGoOfTheClipOfAStateItLeft() {
        let clips = LoadingClipSource(
            table: BehaviorFixture.staticClipPair(left: 3, right: 10), loading: []
        )
        let graph = twoStateGraph(clips: clips)
        graph.update(deltaTime: Self.step)
        #expect(graph.nodeMemory.clipHolds.count == 1)
        graph.raiseEvent(named: "go")
        graph.update(deltaTime: Self.step)
        #expect(graph.nodeMemory.clipHolds.count == 1)
        graph.deactivate()
        #expect(graph.nodeMemory.clipHolds.isEmpty)
    }

    private static func drain(_ source: InstallBehaviorClipSource, times: Int) {
        for _ in 0 ..< times {
            source.drain()
        }
    }

    private static func source(
        names: [String], failing: Set<String> = []
    ) throws -> InstallBehaviorClipSource {
        let clip = try BehaviorFixture.splineClip()
        let folder = InstallBehaviorClipSource.animationPrefix
        let broken = Set(failing.map { folder + $0 + ".hkx" })
        return InstallBehaviorClipSource(
            paths: names.map { folder + $0 + ".hkx" },
            worker: ImmediateAssetLoadWorker<String, SplineBehaviorClip> { path in
                guard !broken.contains(path) else { throw PlayerClipTestError.unreadable(path) }
                return clip
            }
        )
    }

    @Test func eachGraphReadsTheAnimationFolderBesideItsBehaviors() {
        let third = InstallBehaviorClipSource.animationFolder(
            forBehaviorPath: "meshes\\actors\\character\\behaviors\\0_master.hkx"
        )
        let first = InstallBehaviorClipSource.animationFolder(
            forBehaviorPath: "meshes\\actors\\character\\_1stperson\\behaviors\\0_master.hkx"
        )
        #expect(third == InstallBehaviorClipSource.animationPrefix)
        #expect(first == "meshes\\actors\\character\\_1stperson\\animations\\")
        let archive = [
            "meshes\\actors\\character\\animations\\mt_idle.hkx",
            "meshes\\actors\\character\\_1stperson\\animations\\mt_idle.hkx"
        ]
        #expect(BehaviorProjectAsset.clipPaths(archive, in: first) == [archive[1]])
        #expect(BehaviorProjectAsset.clipPaths(archive, in: third) == [archive[0]])
    }
}

private enum PlayerClipTestError: Error {
    case unreadable(String)
}
