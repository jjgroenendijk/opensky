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
            BehaviorClipLeg(start: 0.75, end: 1), BehaviorClipLeg(start: 1, end: 0),
            BehaviorClipLeg(start: 0, end: 0.25)
        ])
        // A mark on the edge belongs to one stretch only.
        #expect(step.legs.filter { $0.crosses(1) }.count == 1)
        #expect(step.legs.filter { $0.crosses(0) }.count == 1)
        let backward = BehaviorPingPongStep(from: 0.5, playsBack: false, advance: -0.25, length: 1)
        #expect(backward.time == 0.25 && !backward.playsBack)
    }
}
