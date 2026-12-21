// Whether a graph takes an event the game sends now: an active machine has a transition on it.

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
import OpenSkyFormatsAnimation
import Testing

struct BehaviorWouldTakeTests {
    /// `Fire` leaves `Wait`; `Other` is declared but no transition uses it.
    private static func graph() -> BehaviorGraphInstance {
        BehaviorStateMachineFixture.waitAndFire(events: ["Fire", "Other"])
    }

    @Test func onlyAnActiveStatesTransitionTakesTheEvent() {
        let graph = Self.graph()
        _ = graph.update(deltaTime: 0.1)
        #expect(graph.wouldTakeEvent(named: "Fire"))
        #expect(!graph.wouldTakeEvent(named: "Other"))
        #expect(!graph.wouldTakeEvent(named: "Missing"))
        graph.raiseEvent(named: "Fire")
        _ = graph.update(deltaTime: 0.1)
        #expect(!graph.wouldTakeEvent(named: "Fire"), "the Fire state has no transition")
    }
}
