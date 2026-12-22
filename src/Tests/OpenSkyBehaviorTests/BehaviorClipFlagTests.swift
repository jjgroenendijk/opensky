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

    /// The sync points of a graph whose one clip plays "walk" for 1 s.
    private func syncPoints(
        mode: Int = 1, speed: Float = 1, triggers: [BehaviorTriggerSpec] = [], flags: Int = 0
    ) throws -> (points: BehaviorClipSyncPoints, cycle: Float?) {
        let clip = try BehaviorFixture.splineClip(annotations: [(time: 0.5, text: "FootLeft")])
        var table = BehaviorObjectTable()
        let array = table.add(BehaviorFixture.clipTriggers(triggers), at: 0x80)
        let root = table.add(
            BehaviorFixture.clipGenerator(
                "walk", animationName: "walk", mode: mode, playbackSpeed: speed, triggers: array,
                flags: flags
            ),
            at: 0x100
        )
        let graph = BehaviorFixture.instance(
            root: root, table: table,
            data: BehaviorFixture.graphData(events: ["FootLeft"], eventFlags: [0x2]),
            clips: BehaviorClipTable(byName: ["walk": clip])
        )
        return try (
            #require(graph.clipPlayback.clipSyncPoints(under: root)),
            graph.clipPlayback.clipCycleDuration(under: root)
        )
    }

    /// The clip's own triggers come first, kept inside the clip, and then the annotations.
    @Test func theListHoldsTriggersBeforeAnnotations() throws {
        let points = try syncPoints(triggers: [
            BehaviorTriggerSpec(localTime: 0.8, eventId: 0),
            BehaviorTriggerSpec(localTime: 3, eventId: 0)
        ]).points
        #expect(points.points.map(\.time) == [0.8, points.length, 0.5])
    }

    @Test func aStillClipHasNoSyncPointsAndNoLoop() throws {
        let still = try syncPoints(speed: 0)
        #expect(still.points.points.isEmpty)
        #expect(still.cycle == nil)
        let backward = try syncPoints(speed: -2)
        #expect(try abs(#require(backward.cycle) - backward.points.length / 2) < 0.0001)
    }

    @Test func aPingPongClipCountsTwiceUnlessItsFlagSaysNot() throws {
        let twice = try syncPoints(mode: 3)
        let once = try syncPoints(mode: 3, flags: 0x2)
        #expect(twice.points.length == 2 * once.points.length)
        #expect(twice.points.points.map(\.time) == [0.5])
        #expect(try abs(#require(twice.cycle) - 2 * #require(once.cycle)) < 0.0001)
    }

    /// On its way back a ping-pong clip is past its end in its sync points' time.
    @Test func aPingPongClipsPlaceGoesPastItsEnd() throws {
        let clip = try BehaviorFixture.splineClip()
        var table = BehaviorObjectTable()
        let root = table.add(
            BehaviorFixture.clipGenerator("walk", animationName: "walk", mode: 3), at: 0x100
        )
        let graph = BehaviorFixture.instance(
            root: root, table: table, clips: BehaviorClipTable(byName: ["walk": clip])
        )
        graph.update(deltaTime: clip.duration + 0.25)
        let place = try #require(graph.clipPlayback.clipLocalTime(under: root))
        #expect(abs(place - clip.duration - 0.25) < 0.001)
        let generator = try #require(graph.object(at: root, as: HKBClipGenerator.self))
        let play = BehaviorClipPlay(
            generator: generator, clip: clip,
            window: BehaviorClipWindow(clip, generator: generator)
        )
        #expect(abs(play.localTime(atSyncTime: place) - clip.duration + 0.25) < 0.001)
        #expect(play.localTime(atSyncTime: 0.1) == 0.1)
    }

    // MARK: - Travel after the end

    /// The ramp clip played once: 30 units in 1 s.
    private func travellingGraph(
        flags: Int, playbackSpeed: Float = 1, startTime: Float = 0
    ) throws -> BehaviorGraphInstance {
        let clip = try BehaviorFixture.splineClip(boneIndex: 0, carriesExtractedMotion: true)
        var table = BehaviorObjectTable()
        let root = table.add(
            BehaviorFixture.clipGenerator(
                "flee", animationName: "flee", mode: 0, playbackSpeed: playbackSpeed,
                startTime: startTime, flags: flags
            ),
            at: 0x100
        )
        return BehaviorFixture.instance(
            root: root, table: table, clips: BehaviorClipTable(byName: ["flee": clip])
        )
    }

    /// The update that reaches the end stops there. Each later one goes on at the clip's own
    /// speed, not at the playback speed.
    @Test func aPlayOnceClipKeepsItsLastSpeedAfterItsEnd() throws {
        let graph = try travellingGraph(flags: 0x1, playbackSpeed: 2)
        #expect(abs(graph.update(deltaTime: 0.4).rootMotion.translation.x - 24) < 0.01)
        #expect(abs(graph.update(deltaTime: 0.4).rootMotion.translation.x - 6) < 0.01)
        for _ in 0 ..< 3 {
            #expect(abs(graph.update(deltaTime: 0.1).rootMotion.translation.x - 3) < 0.01)
        }
        #expect(graph.update(deltaTime: 0).rootMotion.translation.x == 0)
    }

    @Test func aBackwardClipRepeatsItsFirstPiece() throws {
        let graph = try travellingGraph(flags: 0x1, playbackSpeed: -1, startTime: 0.5)
        #expect(abs(graph.update(deltaTime: 0.6).rootMotion.translation.x + 15) < 0.01)
        #expect(abs(graph.update(deltaTime: 0.1).rootMotion.translation.x + 3) < 0.01)
    }

    @Test(arguments: [0, 0x20, 0x21]) func otherFlagsGiveNoTravelAfterTheEnd(
        flags: Int
    ) throws {
        let graph = try travellingGraph(flags: flags)
        graph.update(deltaTime: 1.5)
        #expect(graph.update(deltaTime: 0.1).rootMotion.translation.x == 0)
    }
}
