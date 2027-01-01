// What an event pass does not do: it updates no modifier of the state it enters
// (docs/skyrim/animation/behavior-runtime.md#the-order-of-events).

import Foundation
@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import Testing

struct BehaviorEventPassTests {
    private static let step: Float = 0.1

    /// The casting states of `magicbehavior.hkx`. The flag `want` raises `begin`, which enters
    /// `Casting`. Its modifier raises `stop` when `notCasting` turns true.
    private static func cast() -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let begins = rising(0, in: &table, at: 0x100)
        let stops = rising(1, in: &table, at: 0x200)
        let casting = table.add(
            BehaviorFixture.modifierGenerator("casting", modifier: stops, generator: nil),
            at: 0x300
        )
        let toCasting = table.add(BehaviorStateMachineFixture.transitions([
            BehaviorTransitionSpec(eventId: 0, toStateId: 1)
        ]), at: 0x310)
        let toReady = table.add(BehaviorStateMachineFixture.transitions([
            BehaviorTransitionSpec(eventId: 1, toStateId: 0)
        ]), at: 0x320)
        let states = [
            table.add(BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
                stateId: 0, name: "Ready", transitions: toCasting
            )), at: 0x330),
            table.add(BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
                stateId: 1, name: "Casting", generator: casting, transitions: toReady
            )), at: 0x340)
        ]
        let machine = table.add(
            BehaviorStateMachineFixture.machine("magic", states: states), at: 0x350
        )
        let root = table.add(
            BehaviorFixture.modifierGenerator("root", modifier: begins, generator: machine),
            at: 0x360
        )
        return BehaviorFixture.instance(
            root: root, table: table,
            data: BehaviorFixture.graphData(
                variables: [
                    BehaviorVariableSpec("want", .bool, 0),
                    BehaviorVariableSpec("notCasting", .bool, 1)
                ],
                events: ["begin", "stop"]
            )
        )
    }

    /// Raises event `index` when variable `index` turns true.
    private static func rising(
        _ index: Int, in table: inout BehaviorObjectTable, at place: Int
    ) -> HKXPointerTarget {
        let set = table.add(
            BehaviorFixture.bindingSet([BehaviorBindingSpec("bVariableToTest1", index)]),
            at: place
        )
        return table.add(BSEventOnFalseToTrueModifier(
            modifier: BehaviorFixture.modifierHeader("rising\(index)", bindingSet: set),
            slots: [BSFalseToTrueSlot(
                enableEvent: true, variableToTest: false,
                eventToSend: HKBEventProperty(id: index, payload: nil)
            )],
            unresolved: []
        ), at: place + 0x10)
    }

    private static func begun() -> BehaviorGraphInstance {
        let graph = cast()
        graph.update(deltaTime: step)
        graph.setVariable(.bool(true), named: "want")
        return graph
    }

    @Test func aStateEnteredInAPassGetsItsModifiersInTheNextUpdate() {
        let graph = Self.begun()
        #expect(graph.update(deltaTime: Self.step).firedEvents.map(\.name) == ["begin"])
        #expect(graph.activeStates.last?.stateName == "Casting")

        #expect(graph.update(deltaTime: Self.step).firedEvents.map(\.name) == ["stop"])
        #expect(graph.activeStates.last?.stateName == "Ready")
    }

    /// The clips of a cast clear the flag before the next update, so the state holds.
    @Test func aFlagClearedBeforeTheNextUpdateEndsNothing() {
        let graph = Self.begun()
        graph.update(deltaTime: Self.step)
        graph.setVariable(.bool(false), named: "notCasting")
        graph.update(deltaTime: Self.step)
        #expect(graph.activeStates.last?.stateName == "Casting")
        graph.setVariable(.bool(true), named: "notCasting")
        graph.update(deltaTime: Self.step)
        #expect(graph.activeStates.last?.stateName == "Ready")
    }
}
