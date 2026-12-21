// Ping-pong playback, clip mode 3, over the shared synthetic spline clip, which ramps
// translation.x from 0 to 30 in one second.

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import simd
import Testing

struct BehaviorClipPingPongTests {
    private let tolerance: Float = 0.01

    private static func graph() throws -> BehaviorGraphInstance {
        let clip = try BehaviorFixture.splineClip()
        var table = BehaviorObjectTable()
        let root = table.add(
            BehaviorFixture.clipGenerator("walk", animationName: "walk", mode: 3), at: 0x100
        )
        return BehaviorFixture.instance(
            root: root, table: table, data: BehaviorFixture.graphData(events: []),
            clips: BehaviorClipTable(byName: ["walk": clip])
        )
    }

    @Test func aPingPongClipPlaysForwardAndThenBack() throws {
        let graph = try Self.graph()
        #expect(abs(graph.update(deltaTime: 0.8).bones[1].translation.x - 24) < tolerance)
        // 0.2 s to the end and 0.3 s back is 0.7 s; the last update turns at the start.
        #expect(abs(graph.update(deltaTime: 0.5).bones[1].translation.x - 21) < tolerance)
        #expect(abs(graph.update(deltaTime: 0.5).bones[1].translation.x - 6) < tolerance)
        #expect(abs(graph.update(deltaTime: 0.5).bones[1].translation.x - 9) < tolerance)
    }

    @Test func aPingPongStepTurnsAtEachEdge() {
        let step = BehaviorPingPongStep(from: 0.75, playsBack: false, advance: 1.5, length: 1)
        #expect(step.time == 0.25)
        #expect(!step.playsBack)
        #expect(step.legs == [
            BehaviorClipLeg(start: 0.75, end: 1, countsEnd: true),
            BehaviorClipLeg(start: 1, end: 0, countsEnd: true),
            BehaviorClipLeg(start: 0, end: 0.25)
        ])
        let backward = BehaviorPingPongStep(from: 0.5, playsBack: false, advance: -0.25, length: 1)
        #expect(backward.time == 0.25 && !backward.playsBack)
    }

    @Test func aTurnRaisesAMarkAtTheEndOnceAndAtTheStartTwice() {
        let step = BehaviorPingPongStep(from: 0.75, playsBack: false, advance: 1.5, length: 1)
        let travel = BehaviorClipTravel(legs: step.legs, turns: true)
        #expect(travel.passes(1) == 1)
        #expect(travel.passes(0) == 2)
        #expect(travel.passes(0.5) == 1, "a mark counts on the way back too")
        #expect(travel.passes(0.5, acyclic: true) == 0, "an acyclic one does not")
        #expect(travel.passes(0.8, acyclic: true) == 1)
    }

    @Test func anUpdateCountsItsStartAndNotItsEnd() {
        let first = BehaviorClipTravel.direct(from: 0, to: 0.5)
        #expect(first.passes(0) == 1 && first.passes(0.5) == 0)
        #expect(BehaviorClipTravel.direct(from: 0.5, to: 1).passes(0.5) == 1)
        #expect(BehaviorClipTravel.direct(from: 0.5, to: 1, endsClip: true).passes(1) == 1)
        #expect(BehaviorClipTravel.direct(from: 1, to: 1, endsClip: true).passes(1) == 0)
        let loop = BehaviorClipTravel.looped(2, from: 0.5, to: 0.25, length: 1)
        #expect(loop.passes(1) == 2 && loop.passes(0) == 2 && loop.passes(0.75) == 2)
        #expect(loop.passes(0.75, acyclic: true) == 1, "its clock runs on past the first cycle")
    }
}
