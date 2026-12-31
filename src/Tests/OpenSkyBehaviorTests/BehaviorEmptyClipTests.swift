// A clip whose file is missing or still loads: it runs for 0.01333 s, sets no bone, and plays
// whole once the file is there (docs/skyrim/animation/clip-loading.md).

import Foundation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import OpenSkyGameData
import Testing

/// Answers every name with one hold.
nonisolated private struct HeldClipSource: BehaviorClipSource {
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

struct BehaviorEmptyClipTests {
    private static let step: Float = 1.0 / 30.0

    /// A clip with a trigger at 0.5 s, `hit`, and an acyclic one at 0.1 s, `own`.
    private static func graph(mode: Int, _ hold: BehaviorClipHold) -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let triggers = table.add(
            BehaviorFixture.clipTriggers([
                BehaviorTriggerSpec(
                    localTime: 0.5, eventId: 0, relativeToEnd: false, acyclic: false
                ),
                BehaviorTriggerSpec(
                    localTime: 0.1, eventId: 1, relativeToEnd: false, acyclic: true
                )
            ]),
            at: 0x80
        )
        let root = table.add(
            BehaviorFixture.clipGenerator(
                "walk", animationName: "walk", mode: mode, triggers: triggers
            ),
            at: 0x100
        )
        return BehaviorFixture.instance(
            root: root, table: table,
            data: BehaviorFixture.graphData(events: ["hit", "own"]),
            clips: HeldClipSource(hold: hold)
        )
    }

    private static func names(_ graph: BehaviorGraphInstance, updates: Int) -> [String] {
        (0 ..< updates).flatMap { _ in
            graph.update(deltaTime: step).firedEvents.compactMap(\.name)
        }
    }

    @Test func aPlayOnceClipEndsAtOnceAndFiresItsTriggersOnce() {
        let graph = Self.graph(mode: 0, BehaviorClipHold(.missing))
        #expect(Self.names(graph, updates: 6).sorted() == ["hit", "own"])
        #expect(graph.tally.unresolvedClips["walk"] != nil)
        #expect(!graph.isWaitingForClip)
    }

    @Test func aLoopingClipFiresOnlyItsAcyclicTriggers() {
        let graph = Self.graph(mode: 1, BehaviorClipHold(.missing))
        #expect(Self.names(graph, updates: 40) == ["own"])
    }

    @Test func aMissingClipWritesNoBoneAndDoesNotMove() {
        let graph = Self.graph(mode: 1, BehaviorClipHold(.missing))
        let result = graph.update(deltaTime: Self.step)
        #expect(result.unset.isEveryBone)
        #expect(result.rootMotion == .identity)
        #expect(result.bones == BehaviorFixture.skeleton().referencePose)
    }

    /// The wait fired the triggers, and the clip fires them again when it plays.
    @Test func theClipPlaysWholeWhenItsFileArrives() throws {
        let hold = BehaviorClipHold(.loading)
        let graph = Self.graph(mode: 0, hold)
        #expect(Self.names(graph, updates: 10).sorted() == ["hit", "own"])
        #expect(graph.isWaitingForClip)
        hold.state = try .loaded(BehaviorFixture.splineClip())
        let first = graph.update(deltaTime: 0.1)
        #expect(abs(first.bones[1].translation.x - 3) < 0.05, "it starts from its start time")
        #expect(!graph.isWaitingForClip)
        #expect(Self.names(graph, updates: 30).contains("hit"))
    }

    /// The other child gives a bone its full value, not half of it.
    @Test(arguments: [false, true])
    func aSiblingGivesTheWholeBoneInABlend(additive: Bool) {
        var table = BehaviorObjectTable()
        let children = ["left", "gone"].enumerated().map { index, name in
            let clip = table.add(
                BehaviorFixture.clipGenerator(name, animationName: name), at: 0x100 + index * 0x10
            )
            return table.add(
                BehaviorFixture.blenderChild(generator: clip, weight: 1), at: 0x200 + index * 0x10
            )
        }
        let root = table.add(BehaviorFixture.blender("blend", children: children), at: 0x300)
        let graph = BehaviorFixture.instance(
            root: root, table: table,
            clips: BehaviorClipTable(byName: [
                "left": BehaviorStaticClip(
                    samples: [BehaviorFixture.sample(bone: 1, x: 8)], isAdditive: additive
                )
            ])
        )
        #expect(graph.update(deltaTime: Self.step).bones[1].translation.x == 8)
    }
}
