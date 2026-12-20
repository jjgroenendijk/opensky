// A held synchronized clip keeps its first pose and raises nothing; its time-0 events
// fire on the first update after the hold (docs/skyrim/animation/paired-animations.md).

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import Testing

struct SynchronizedClipHoldTests {
    private func graph() throws -> BehaviorGraphInstance {
        let clip = try BehaviorFixture.splineClip(annotations: [(time: 0, text: "NPCpairedStop")])
        var table = BehaviorObjectTable()
        let inner = table.add(
            BehaviorFixture.clipGenerator("kill", animationName: "kill"), at: 0x100
        )
        let root = table.add(
            BSSynchronizedClipGenerator(
                node: BehaviorFixture.nodeHeader("sync"), clipGenerator: inner,
                syncAnimPrefix: nil, syncClipIgnoreMarkPlacement: false, getToMarkTime: 0.4,
                markErrorThreshold: 0.25, leadCharacter: true, reorientSupportChar: true,
                applyMotionFromRoot: false, animationBindingIndex: -1, unresolved: []
            ),
            at: 0x150
        )
        return BehaviorFixture.instance(
            root: root, table: table,
            data: BehaviorFixture.graphData(events: ["pairedStop"]),
            clips: BehaviorClipTable(byName: ["kill": clip])
        )
    }

    @Test func aHeldClipStaysAtItsStartAndRaisesItsTimeZeroEventsOnRelease() throws {
        let graph = try graph()
        graph.holdsSynchronizedClips = true
        for _ in 0 ..< 2 {
            #expect(graph.update(deltaTime: 0.3).firedEvents.isEmpty)
            #expect(graph.synchronizedMark?.clipProgress == 0)
        }
        graph.holdsSynchronizedClips = false
        graph.update(deltaTime: 0.1)
        #expect((graph.synchronizedMark?.clipProgress ?? 0) > 0)
        // An event raised in one update is active, and returned, on the next.
        let fired = graph.update(deltaTime: 0.1).firedEvents.compactMap(\.name)
        #expect(fired == ["pairedStop"])
    }

    @Test func theMarkCarriesTheGeneratorsThresholdAndLeadFlag() throws {
        let graph = try graph()
        graph.update(deltaTime: 0.1)
        #expect(graph.synchronizedMark == BehaviorSynchronizedMark(
            getToMarkTime: 0.4, reorientsSupportCharacter: true, markErrorThreshold: 0.25,
            leadsPair: true, clipProgress: graph.synchronizedMark?.clipProgress ?? -1
        ))
    }
}
