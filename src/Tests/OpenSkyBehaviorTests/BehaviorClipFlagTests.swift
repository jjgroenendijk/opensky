// The clip generator flags and the silent event flag
// (docs/skyrim/animation/behavior-clips.md#clip-triggers-and-annotations).

import Foundation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import Testing

struct BehaviorClipFlagTests {
    /// A looping clip with "FootLeft" as an annotation at 0.5 s and as an authored trigger at
    /// 0.3 s, and the dotted annotation "SoundPlay.Clap" at 0.5 s.
    private func markedGraph(
        flags: Int = 0, eventFlags: [UInt32] = [0, 0]
    ) throws -> BehaviorGraphInstance {
        let clip = try BehaviorFixture.splineClip(annotations: [
            (time: 0.5, text: "FootLeft"), (time: 0.5, text: "SoundPlay.Clap")
        ])
        var table = BehaviorObjectTable()
        let triggers = table.add(
            BehaviorFixture.clipTriggers([BehaviorTriggerSpec(localTime: 0.3, eventId: 0)]),
            at: 0x80
        )
        let root = table.add(
            BehaviorFixture.clipGenerator(
                "walk", animationName: "walk", triggers: triggers, flags: flags
            ),
            at: 0x100
        )
        return BehaviorFixture.instance(
            root: root, table: table,
            data: BehaviorFixture.graphData(
                events: ["FootLeft", "SoundPlay"], eventFlags: eventFlags
            ),
            clips: BehaviorClipTable(byName: ["walk": clip])
        )
    }

    /// Every event of the first 0.8 s, and the whole texts the listeners hear.
    private func heard(
        _ graph: BehaviorGraphInstance
    ) -> (events: [String], texts: [String]) {
        var (events, texts) = ([String](), [String]())
        for _ in 0 ..< 8 {
            let result = graph.update(deltaTime: 0.1)
            events += result.firedEvents.compactMap(\.name)
            texts += result.unboundEvents
        }
        return (events, texts)
    }

    @Test func anAnnotationAndATriggerOfOneEventBothFire() throws {
        let result = try heard(markedGraph())
        #expect(result.events == ["FootLeft", "FootLeft", "SoundPlay"])
        #expect(result.texts == ["SoundPlay.Clap"])
    }

    @Test func aClipThatSkipsAnnotationsRaisesOnlyItsAuthoredTriggers() throws {
        let result = try heard(markedGraph(flags: 0x10))
        #expect(result.events == ["FootLeft"])
        #expect(result.texts.isEmpty)
    }

    @Test func aClipRaisesNoSilentEvent() throws {
        let result = try heard(markedGraph(eventFlags: [0x1, 0x1]))
        #expect(result.events.isEmpty)
        #expect(result.texts.isEmpty)
    }

    /// A clip's sync points are its events, so the annotations of the flag give none.
    @Test func theSyncPointsAreTheEventsTheClipRaises() throws {
        func times(flags: Int) throws -> [Float] {
            let graph = try markedGraph(flags: flags, eventFlags: [0x2, 0])
            let generator = try #require(
                graph.object(at: BehaviorFixture.target(0x100), as: HKBClipGenerator.self)
            )
            let clip = try #require(graph.clip(named: "walk", bindingIndex: -1))
            let window = BehaviorClipWindow(clip, generator: generator)
            let play = BehaviorClipPlay(generator: generator, clip: clip, window: window)
            return graph.clipPlayback.syncPoints(of: play).points.map(\.time)
        }
        #expect(try times(flags: 0) == [0.3, 0.5])
        #expect(try times(flags: 0x10) == [0.3])
    }
}
