// When an event moves a graph: in the update that raised it, before the next request from
// outside (docs/skyrim/animation/behavior-runtime.md#the-order-of-events).

import Foundation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import Testing

struct BehaviorEventOrderTests {
    private static let step: Float = 0.1
    private static let events = ["out", "attackStop", "draw", "alarm"]

    /// The bow of `1hm_behavior.hkx`. The equip clip sends `out`, which enters the weapon
    /// machine at its ready state. That state sends `attackStop`, which ends a draw.
    private static func bow() -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let triggers = table.add(BehaviorFixture.clipTriggers([
            BehaviorTriggerSpec(localTime: 0.25, eventId: 0)
        ]), at: 0x100)
        let equipClip = table.add(BehaviorFixture.clipGenerator(
            "equip", animationName: "left", triggers: triggers
        ), at: 0x110)
        let toAttack = table.add(BehaviorStateMachineFixture.transitions([
            BehaviorTransitionSpec(eventId: 2, toStateId: 1)
        ]), at: 0x120)
        let toReady = table.add(BehaviorStateMachineFixture.transitions([
            BehaviorTransitionSpec(eventId: 1, toStateId: 0)
        ]), at: 0x130)
        let stops = table.add(BehaviorStateMachineFixture.notifyEvents([1]), at: 0x140)
        let ready = table.add(BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
            stateId: 0, name: "Ready", transitions: toAttack, enterNotifyEvents: stops
        )), at: 0x150)
        let attack = table.add(BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
            stateId: 1, name: "Attack", transitions: toReady
        )), at: 0x160)
        let weapon = table.add(
            BehaviorStateMachineFixture.machine("weapon", states: [ready, attack]), at: 0x170
        )
        let toReadied = table.add(BehaviorStateMachineFixture.transitions([
            BehaviorTransitionSpec(eventId: 0, toStateId: 1)
        ]), at: 0x180)
        let equip = table.add(BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
            stateId: 0, name: "Equip", generator: equipClip, transitions: toReadied
        )), at: 0x190)
        let readied = table.add(BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
            stateId: 1, name: "Readied", generator: weapon
        )), at: 0x1A0)
        return BehaviorFixture.instance(
            root: table.add(
                BehaviorStateMachineFixture.machine("root", states: [equip, readied]), at: 0x1B0
            ),
            table: table, data: BehaviorFixture.graphData(events: events),
            clips: BehaviorFixture.staticClipPair(left: 0, right: 10)
        )
    }

    /// An actor asks for the draw on every update until the graph takes it.
    @Test func aDrawAskedForDuringTheEquipClipIsNotEndedByTheReadyState() {
        let graph = Self.bow()
        var updates = 0
        repeat {
            graph.raiseEvent(named: "draw")
            graph.update(deltaTime: Self.step)
            updates += 1
        } while
            graph.handledEvent(named: "draw") != true && updates < 10
        #expect(updates == 4, "one update after the clip sent `out`")
        for _ in 0 ..< 3 {
            graph.update(deltaTime: Self.step)
        }
        #expect(graph.activeStates.last?.stateName == "Attack")
    }

    @Test func theEventsOfANewStateAreHeardInTheUpdateThatEntersIt() {
        let graph = Self.bow()
        var fired: [[String]] = []
        for _ in 0 ..< 3 {
            fired.append(graph.update(deltaTime: Self.step).firedEvents.compactMap(\.name))
        }
        #expect(fired == [[], [], ["out", "attackStop"]])
        #expect(graph.activeStates.last?.stateName == "Ready")
    }

    /// Two states that send each other away would never come to rest.
    @Test func anEndlessChainOfEventsStopsAfterFivePasses() {
        var table = BehaviorObjectTable()
        var states: [HKXPointerTarget?] = []
        for id in 0 ..< 2 {
            let place = 0x100 + id * 0x100
            let leave = table.add(BehaviorStateMachineFixture.transitions([
                BehaviorTransitionSpec(eventId: id, toStateId: 1 - id)
            ]), at: place)
            let enter = table.add(BehaviorStateMachineFixture.notifyEvents([id]), at: place + 0x10)
            states.append(table.add(BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
                stateId: id, name: "State\(id)", transitions: leave, enterNotifyEvents: enter
            )), at: place + 0x20))
        }
        let graph = BehaviorFixture.instance(
            root: table.add(BehaviorStateMachineFixture.machine("loop", states: states), at: 0x400),
            table: table, data: BehaviorFixture.graphData(events: Self.events)
        )
        graph.update(deltaTime: Self.step)
        #expect(graph.activeStates.last?.stateName == "State1", "entered 0, then moved 5 times")
        #expect(graph.events.pending.isEmpty)
        graph.update(deltaTime: Self.step)
        #expect(graph.activeStates.last?.stateName == "State1")
    }

    @Test func anEventRaisedTwiceInOnePassCountsOnce() {
        var queue = BehaviorEventQueue(data: BehaviorFixture.graphData(events: Self.events))
        queue.raise(id: 0)
        queue.raise(id: 0, payload: "a")
        queue.raise(id: 0)
        #expect(queue.beginUpdate().map(\.payload) == [nil, "a"])
        queue.dropsRepeats = true
        queue.raise(id: 0)
        queue.raise(id: 3)
        #expect(queue.beginUpdate(isSettling: true).map(\.name) == ["alarm"])
        queue.dropsRepeats = false
        queue.raise(id: 0)
        #expect(queue.beginUpdate().map(\.name) == ["out"])
    }
}
