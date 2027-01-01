// How long the clip that an event would start takes to reach a mark
// (docs/skyrim/combat/npc-aim.md#the-time-until-the-shot-leaves).

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import Testing

struct BehaviorMarkTimingTests {
    private typealias Machines = BehaviorStateMachineFixture

    /// "Wait" goes to "Fire" on event 0. The fire clip lasts a second, has `arrowRelease` at
    /// 0.5 s, and event 2 as a trigger at 0.25 s.
    private static func graph(playbackSpeed: Float = 1) throws -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let wait = table.add(
            BehaviorFixture.clipGenerator("wait", animationName: "wait"), at: 0x100
        )
        let triggers = table.add(
            BehaviorFixture.clipTriggers([BehaviorTriggerSpec(localTime: 0.25, eventId: 2)]),
            at: 0x108
        )
        let fire = table.add(
            BehaviorFixture.clipGenerator(
                "fire", animationName: "fire", mode: 0, playbackSpeed: playbackSpeed,
                startTime: 0, triggers: triggers
            ), at: 0x110
        )
        let leave = table.add(
            Machines.transitions([BehaviorTransitionSpec(eventId: 0, toStateId: 1)]), at: 0x200
        )
        let states = [
            BehaviorStateSpec(stateId: 0, name: "Wait", generator: wait, transitions: leave),
            BehaviorStateSpec(stateId: 1, name: "Fire", generator: fire)
        ].enumerated().map { index, spec in
            table.add(Machines.stateInfo(spec), at: 0x300 + index * 0x10)
        }
        let root = table.add(Machines.machine("bow", states: states), at: 0x400)
        let clip = try BehaviorFixture.splineClip(
            annotations: [(time: 0.5, text: "arrowRelease.now")]
        )
        return BehaviorFixture.instance(
            root: root, table: table,
            data: BehaviorFixture.graphData(events: ["attackRelease", "other", "trigger"]),
            clips: BehaviorClipTable(byName: ["wait": clip, "fire": clip])
        )
    }

    @Test func theTimeIsReadWithoutPlayingTheClip() throws {
        let graph = try Self.graph()
        _ = graph.update(deltaTime: 0.1)
        #expect(graph.seconds(until: "ArrowRelease", after: "attackRelease") == 0.5)
        #expect(graph.seconds(until: "trigger", after: "attackRelease") == 0.25)
        #expect(graph.wouldTakeEvent(named: "attackRelease"), "the graph did not move")
    }

    @Test func aFasterClipReachesItsMarkSooner() throws {
        let graph = try Self.graph(playbackSpeed: 2)
        _ = graph.update(deltaTime: 0.1)
        #expect(graph.seconds(until: "arrowRelease", after: "attackRelease") == 0.25)
    }

    @Test func noTimeWithoutTheMarkOrTheTransition() throws {
        let graph = try Self.graph()
        _ = graph.update(deltaTime: 0.1)
        #expect(graph.seconds(until: "missing", after: "attackRelease") == nil)
        #expect(graph.seconds(until: "arrowRelease", after: "other") == nil)
        #expect(graph.seconds(until: "arrowRelease", after: "unknown") == nil)
        graph.raiseEvent(named: "attackRelease")
        _ = graph.update(deltaTime: 0.1)
        #expect(graph.seconds(until: "arrowRelease", after: "attackRelease") == nil)
    }
}
