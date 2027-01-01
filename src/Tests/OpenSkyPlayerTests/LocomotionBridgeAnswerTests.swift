// What the game answers to a graph update reaches the graph before its next update.
// No game assets.

@testable import OpenSkyPlayer
import Testing

@MainActor
struct LocomotionBridgeAnswerTests {
    private typealias Support = LocomotionBridgeTests

    @Test func eachGraphUpdateGetsItsAnswerBeforeTheNext() {
        let bridge = LocomotionBridge(configuration: .synthetic, graph: Support.graph())
        var heard: [[String]] = []
        bridge.answerGraphEvents = { events in
            heard.append(events)
            return events.contains(LocomotionGraphNames.jumpLandEnd)
                ? [LocomotionGraphNames.sneakStart] : []
        }
        bridge.raise(LocomotionGraphNames.jumpLandEnd)
        #expect(Support.raised(bridge, LocomotionGraphNames.sneakStart) == 0)
        _ = bridge.plan(Support.state())
        #expect(heard.count == 1)
        #expect(Support.raised(bridge, LocomotionGraphNames.sneakStart) == 1)
        _ = bridge.plan(Support.state())
        #expect(heard.count == 2)
        #expect(heard.last?.contains(LocomotionGraphNames.sneakStart) == true)
    }
}
