// `hkbBehaviorReferenceGenerator` event crossing. The vanilla player graph
// keeps locomotion in a referenced file, so a wrong crossing breaks everything
// after it.

import Foundation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import Testing

/// A `BehaviorGraphInstance.ReferenceSource` backed by instances the test already built.
struct BehaviorReferenceTable: BehaviorGraphInstance.ReferenceSource {
    let graphs: [String: BehaviorGraphInstance]

    func behavior(
        named name: String,
        skeleton _: BehaviorSkeleton,
        clips _: any BehaviorClipSource
    ) -> BehaviorGraphInstance? {
        graphs[BehaviorGraphInstance.ChildGraphs.referenceKey(name)]
    }
}

struct BehaviorReferenceTests {
    /// Events cross the seam once each way and then stop. The parent raises
    /// `poke`; the child's new state raises `pong`. If the parent echoed the
    /// child's active set, events would bounce every update and flood
    /// `LocomotionGraphEventQueue`.
    @Test func anEventCrossesTheReferenceSeamOnceInEachDirection() {
        let child = Self.child()
        let parent = Self.parent(references: BehaviorReferenceTable(
            graphs: ["child.hkx": child]
        ))
        #expect(parent.raiseEvent(named: "poke"))

        var counts: [String: Int] = [:]
        for _ in 0 ..< 20 {
            for event in parent.update(deltaTime: 1 / 30).firedEvents {
                counts[event.name ?? "", default: 0] += 1
            }
        }
        #expect(counts["poke"] == 1)
        #expect(counts["pong"] == 1, "the child's own event echoed back down and up again")
    }

    /// A reference the source cannot answer leaves the parent's own events
    /// alone rather than dropping them, so the unresolved case stays the tallied
    /// no-op it was.
    @Test func anUnresolvedReferenceStillDeliversTheParentsOwnEvents() {
        let parent = Self.parent(references: BehaviorReferenceTable(graphs: [:]))
        #expect(parent.raiseEvent(named: "poke"))

        #expect(parent.update(deltaTime: 1 / 30).firedEvents.map(\.name) == ["poke"])
        #expect(parent.update(deltaTime: 1 / 30).firedEvents.isEmpty)
        #expect(parent.tally.featureGaps["unresolvedBehaviorReference"] ?? 0 > 0)
    }

    /// `1hm_behavior.hkx` picks the bow or the sword state as its machine enters.
    /// A child that kept running from the last draw would keep the old weapon.
    @Test func aReferenceThatStopsBeingReachedRestartsItsGraph() {
        let child = Self.child()
        let parent = Self.parent(references: BehaviorReferenceTable(
            graphs: ["child.hkx": child]
        ))
        parent.raiseEvent(named: "poke")
        for _ in 0 ..< 3 {
            parent.update(deltaTime: 1 / 30)
        }
        #expect(child.activeStates.contains { $0.stateName == "Answered" })

        parent.deactivateNodes(Set([parent.root].compactMap(\.self)))
        #expect(!child.isActive)
        parent.update(deltaTime: 1 / 30)
        #expect(child.activeStates.contains { $0.stateName == "Waiting" })
    }

    /// A kill move's event is declared in `1hm_behavior.hkx` alone, not in the master graph
    /// that references it. Havok shares one event name space, so the name still reaches it.
    @Test func anEventOnlyTheReferencedGraphDeclaresReachesIt() {
        let child = Self.child()
        let parent = Self.parent(
            references: BehaviorReferenceTable(graphs: ["child.hkx": child]), events: ["other"]
        )
        #expect(!parent.raiseEvent(named: "nobody"))
        #expect(parent.raiseEvent(named: "poke"), "a file counts before its graph first runs")
        parent.update(deltaTime: 1 / 30)
        #expect(parent.raiseEvent(named: "poke"))
        #expect(parent.declaresEvent(named: "POKE"))
        for _ in 0 ..< 3 {
            parent.update(deltaTime: 1 / 30)
        }
        #expect(child.activeStates.contains { $0.stateName == "Answered" })
    }

    /// Asking for a name reaches no reference, so a file that is absent is not counted
    /// as an unresolved reference until an update reaches it.
    @Test func aNameLookupOverAnAbsentFileTalliesNothing() {
        let parent = Self.parent(
            references: BehaviorReferenceTable(graphs: [:]), events: ["other"]
        )
        #expect(!parent.raiseEvent(named: "poke"))
        #expect(parent.tally.featureGaps["unresolvedBehaviorReference"] == nil)
        parent.update(deltaTime: 1 / 30)
        #expect(parent.tally.featureGaps["unresolvedBehaviorReference"] ?? 0 > 0)
    }

    // MARK: - Graphs

    private static let events = ["poke", "pong"]

    /// A graph whose whole content is one reference to `child.hkx`.
    private static func parent(
        references: some BehaviorGraphInstance.ReferenceSource,
        events: [String] = events
    ) -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let root = table.add(
            HKBBehaviorReferenceGenerator(
                node: BehaviorFixture.nodeHeader("reference"),
                behaviorName: "child.hkx",
                unresolved: []
            ),
            at: 0x100
        )
        let graph = BehaviorFixture.instance(
            root: root, table: table, data: BehaviorFixture.graphData(events: events)
        )
        graph.references = references
        return graph
    }

    /// A two-state machine that moves to `Answered` on `poke` and raises `pong`
    /// as it enters.
    private static func child() -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let transitions = table.add(
            BehaviorStateMachineFixture.transitions([
                BehaviorTransitionSpec(eventId: 0, toStateId: 1)
            ]),
            at: 0x200
        )
        let notify = table.add(BehaviorStateMachineFixture.notifyEvents([1]), at: 0x210)
        let waiting = table.add(
            BehaviorStateMachineFixture.stateInfo(
                BehaviorStateSpec(stateId: 0, name: "Waiting", transitions: transitions)
            ),
            at: 0x220
        )
        let answered = table.add(
            BehaviorStateMachineFixture.stateInfo(
                BehaviorStateSpec(stateId: 1, name: "Answered", enterNotifyEvents: notify)
            ),
            at: 0x230
        )
        let root = table.add(
            BehaviorStateMachineFixture.machine("child", states: [waiting, answered]),
            at: 0x240
        )
        return BehaviorFixture.instance(
            root: root, table: table, data: BehaviorFixture.graphData(events: events)
        )
    }
}
