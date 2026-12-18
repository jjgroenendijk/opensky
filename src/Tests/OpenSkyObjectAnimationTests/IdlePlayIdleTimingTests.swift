// A graph shaped like `IdlePlayIdle` plays a clamped mesh sequence once, at its own
// frequency, in graph seconds. The roadside bird flock uses it for its 6.667 s flight.

import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import OpenSkyFormatsMesh
@testable import OpenSkyObjectAnimation
import Testing

struct IdlePlayIdleTimingTests {
    private static let flightLength: Float = 6.667
    private static let step: Float = 1 / 30

    private static func sequence(_ name: String, stop: Float) -> NIFSequence {
        NIFSequence(
            name: name,
            timing: ControllerTiming(
                cycle: .clamp, frequency: 1, phase: 0, startTime: 0, stopTime: stop
            ),
            textKeys: [NIFKey(time: 0, value: "start"), NIFKey(time: stop, value: "end")],
            tracks: []
        )
    }

    /// Idle holds `AnimIdle`; `PlayAnim01` moves to `AnimPlay`; its `end` key moves back.
    private static func graph() -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let idleSequence = table.add(
            BGSGamebryoSequenceGenerator(
                node: BehaviorFixture.nodeHeader("IdleSequence"),
                sequence: "AnimIdle", blendModeFunction: 0, percent: 1, unresolved: []
            ),
            at: 0x100
        )
        let playSequence = table.add(
            BGSGamebryoSequenceGenerator(
                node: BehaviorFixture.nodeHeader("PlaySequence"),
                sequence: "AnimPlay", blendModeFunction: 0, percent: 1, unresolved: []
            ),
            at: 0x110
        )
        let toPlay = table.add(
            BehaviorStateMachineFixture.transitions([.init(eventId: 0, toStateId: 1)]),
            at: 0x200
        )
        let toIdle = table.add(
            BehaviorStateMachineFixture.transitions([.init(eventId: 1, toStateId: 0)]),
            at: 0x210
        )
        let idle = table.add(
            BehaviorStateMachineFixture.stateInfo(
                .init(stateId: 0, name: "IdleState", generator: idleSequence, transitions: toPlay)
            ),
            at: 0x300
        )
        let play = table.add(
            BehaviorStateMachineFixture.stateInfo(
                .init(stateId: 1, name: "PlayState", generator: playSequence, transitions: toIdle)
            ),
            at: 0x310
        )
        let root = table.add(
            BehaviorStateMachineFixture.machine("IdlePlayIdle", states: [idle, play]),
            at: 0x400
        )
        let graph = BehaviorFixture.instance(
            root: root, table: table,
            data: BehaviorFixture.graphData(events: ["PlayAnim01", "end"])
        )
        graph.sequenceClock = GamebryoSequenceClock(timings: GamebryoSequenceTiming.byName([
            sequence("AnimIdle", stop: 0.033), sequence("AnimPlay", stop: flightLength)
        ]))
        return graph
    }

    @Test func theFlightEndsAfterItsLengthInGraphSeconds() {
        let graph = Self.graph()
        graph.update(deltaTime: Self.step)
        #expect(graph.gamebryoSequences == ["AnimIdle"])
        for _ in 0 ..< 60 {
            graph.update(deltaTime: Self.step)
        }
        #expect(graph.gamebryoSequences == ["AnimIdle"], "the birds hold still until told")

        #expect(graph.raiseEvent(named: "PlayAnim01"))
        var flown: Float = 0
        var steps = 0
        while graph.gamebryoSequences != ["AnimIdle"] || steps == 0, steps < 1000 {
            graph.update(deltaTime: Self.step)
            if graph.gamebryoSequences == ["AnimPlay"] {
                flown += Self.step
            }
            steps += 1
        }

        // The sequence stands at 0 on its first step, so it passes `end` one step after
        // `flightLength` of play, and the graph leaves on the step after the key.
        #expect(abs(flown - Self.flightLength) <= 3 * Self.step)
        for _ in 0 ..< 300 {
            graph.update(deltaTime: Self.step)
        }
        #expect(graph.gamebryoSequences == ["AnimIdle"], "the flight plays only once")
    }

    @Test func theFlightPoseFollowsGraphSecondsAtFrequencyOne() {
        let play = Self.sequence("AnimPlay", stop: Self.flightLength)
        #expect(play.keyTime(after: 1) == 1)
        #expect(play.keyTime(after: 3.5) == 3.5)
        #expect(play.keyTime(after: 20) == Self.flightLength, "a clamped flight holds its end")
    }
}
