// The events of a state that fades out
// (docs/skyrim/animation/behavior-state-machines.md#events-during-a-crossfade).

import Foundation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import Testing

struct BehaviorSilentSideTests {
    private static let step: Float = 0.1
    private static let events = ["go", "mark", "innerExit", "inner", "newMark", "stopped"]

    /// "Old" runs a machine whose clip marks at 0.25 s. "New" runs a clip that marks at 0.05 s.
    /// With `sharesOld`, "New" runs the contents of "Old" too.
    private struct Fade {
        var table = BehaviorObjectTable()
        let root: HKXPointerTarget

        init(eventMode: Int, duration: Float = 0.4, sharesOld: Bool = false) {
            let marks = table.add(BehaviorFixture.clipTriggers([
                BehaviorTriggerSpec(localTime: 0.25, eventId: 1)
            ]), at: 0x100)
            let clip = table.add(BehaviorFixture.clipGenerator(
                "old", animationName: "left", triggers: marks
            ), at: 0x110)
            let exits = table.add(BehaviorStateMachineFixture.notifyEvents([2]), at: 0x120)
            let innerMoves = table.add(BehaviorStateMachineFixture.transitions([
                BehaviorTransitionSpec(eventId: 3, toStateId: 1)
            ]), at: 0x130)
            let first = table.add(BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
                stateId: 0, name: "First", generator: clip, transitions: innerMoves,
                exitNotifyEvents: exits
            )), at: 0x140)
            let second = table.add(BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
                stateId: 1, name: "Second", generator: clip
            )), at: 0x150)
            let inner = table.add(
                BehaviorStateMachineFixture.machine("inner", states: [first, second]), at: 0x160
            )
            let stops = table.add(BSEventOnDeactivateModifier(
                modifier: BehaviorFixture.modifierHeader("stops"),
                event: HKBEventProperty(id: 5, payload: nil), unresolved: []
            ), at: 0x170)
            let wrapped = table.add(BehaviorFixture.modifierGenerator(
                "wrapped", modifier: stops, generator: inner
            ), at: 0x180)
            let newMarks = table.add(BehaviorFixture.clipTriggers([
                BehaviorTriggerSpec(localTime: 0.05, eventId: 4)
            ]), at: 0x190)
            let newClip = table.add(BehaviorFixture.clipGenerator(
                "new", animationName: "right", triggers: newMarks
            ), at: 0x1A0)
            let effect = table.add(BehaviorStateMachineFixture.blendingEffect(
                duration: duration, eventMode: eventMode
            ), at: 0x1B0)
            let moves = table.add(BehaviorStateMachineFixture.transitions([
                BehaviorTransitionSpec(eventId: 0, toStateId: 1, effect: effect)
            ]), at: 0x1C0)
            let old = table.add(BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
                stateId: 0, name: "Old", generator: wrapped, transitions: moves
            )), at: 0x1D0)
            let new = table.add(BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
                stateId: 1, name: "New", generator: sharesOld ? wrapped : newClip
            )), at: 0x1E0)
            root = table.add(
                BehaviorStateMachineFixture.machine("outer", states: [old, new]), at: 0x1F0
            )
        }

        func instance() -> BehaviorGraphInstance {
            BehaviorFixture.instance(
                root: root, table: table,
                data: BehaviorFixture.graphData(events: BehaviorSilentSideTests.events),
                clips: BehaviorFixture.staticClipPair(left: 0, right: 10)
            )
        }
    }

    private static func fired(_ graph: BehaviorGraphInstance, updates: Int) -> [[String]] {
        (0 ..< updates).map { _ in
            graph.update(deltaTime: step).firedEvents.compactMap(\.name)
        }
    }

    /// The old clip passes its mark in the third update, and its modifier stops at the end.
    @Test(arguments: [0, 2, 7])
    func theOldSideOfABlendIsSilent(eventMode: Int) {
        let graph = Fade(eventMode: eventMode).instance()
        graph.update(deltaTime: Self.step)
        graph.raiseEvent(named: "go")
        #expect(Self.fired(graph, updates: 6) == [
            ["go", "innerExit", "newMark"],
            [],
            [],
            [],
            [],
            []
        ])
    }

    @Test func aBlendCanKeepTheEventsOfBothSides() {
        let graph = Fade(eventMode: 1).instance()
        graph.update(deltaTime: Self.step)
        graph.raiseEvent(named: "go")
        let fired = Self.fired(graph, updates: 6)
        #expect(fired.prefix(2) == [["go", "innerExit", "newMark"], ["mark"]])
        #expect(fired.flatMap(\.self).count { $0 == "innerExit" } == 1)
        #expect(fired.flatMap(\.self).contains("stopped"))
    }

    @Test func aBlendCanSilenceTheNewSide() {
        let graph = Fade(eventMode: 3).instance()
        graph.update(deltaTime: Self.step)
        graph.raiseEvent(named: "go")
        #expect(Self.fired(graph, updates: 2) == [["go", "innerExit"], ["mark"]])
    }

    @Test func aMachineInTheOldStateTakesNoEvent() {
        let graph = Fade(eventMode: 0).instance()
        graph.update(deltaTime: Self.step)
        graph.raiseEvent(named: "go")
        graph.update(deltaTime: Self.step)
        graph.raiseEvent(named: "inner")
        graph.update(deltaTime: Self.step)
        #expect(graph.activeStates.map(\.stateName) == ["New", "First"])
        #expect(graph.handledEvent(named: "inner") == false)
    }

    @Test func aNodeOfBothStatesKeepsItsEvents() {
        let graph = Fade(eventMode: 0, sharesOld: true).instance()
        graph.update(deltaTime: Self.step)
        graph.raiseEvent(named: "go")
        #expect(Self.fired(graph, updates: 2) == [["go"], ["mark"]])
    }

    /// A blend without length shows the new state at once, and the old one ends in silence.
    @Test func aBlendOfNoLengthEndsTheOldSideInSilence() {
        let graph = Fade(eventMode: 0, duration: 0).instance()
        graph.update(deltaTime: Self.step)
        graph.raiseEvent(named: "go")
        #expect(Self.fired(graph, updates: 2) == [["go", "innerExit", "newMark"], []])
    }
}
