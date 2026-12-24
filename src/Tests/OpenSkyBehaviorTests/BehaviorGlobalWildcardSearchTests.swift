// The search for a global wildcard: any depth of file references, matched by name, and only
// for an event that no active node takes.
// See docs/skyrim/animation/behavior-state-machines.md#global-wildcards.

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import Testing

struct BehaviorGlobalWildcardSearchTests {
    private static let step: Float = 1 / 30
    private static let global = BehaviorTransitionFlag.globalWildcard
        | BehaviorTransitionFlag.localWildcard | BehaviorTransitionFlag.disableCondition

    /// The cart's quick exit: the top file does not declare the event, and the wildcard is two
    /// files down.
    @Test func aWildcardTwoFilesDownFiresOnAnEventTheTopFileDoesNotDeclare() {
        let idles = Self.bindGraph()
        let locomotion = Self.graph(events: ["bind"], seat: nil, walk: .file("idles.hkx"))
        let top = Self.graph(events: ["other"], seat: nil, walk: .file("locomotion.hkx"))
        top.references = BehaviorReferenceTable(
            graphs: ["idles.hkx": idles, "locomotion.hkx": locomotion]
        )
        top.update(deltaTime: Self.step)
        #expect(top.activeStates.map(\.stateName) == ["Seat"])

        #expect(top.raiseEvent(named: "bind"))
        top.update(deltaTime: Self.step)
        #expect(top.activeStates.map(\.stateName) == ["Walk", "Walk", "Bound"])
        #expect(top.handledEvent(named: "bind") == true)
        #expect(top.raiseEvent(named: "bind"))
        top.update(deltaTime: Self.step)
        #expect(top.handledEvent(named: "bind") == false, "the wildcard's machine is active")
    }

    /// A transition that its condition blocks takes nothing, so the search goes on.
    @Test(arguments: [(true, ["Seat", "Grip"]), (false, ["Walk", "Bound"])])
    func anEventThatAnActiveMachineTakesStartsNoWildcard(takes: Bool, expected: [String]) {
        let graph = Self.graph(
            events: ["bind"], seat: .hands(takesBind: takes), walk: .file("idles.hkx")
        )
        graph.references = BehaviorReferenceTable(graphs: ["idles.hkx": Self.bindGraph()])
        graph.update(deltaTime: Self.step)
        graph.raiseEvent(named: "bind")
        graph.update(deltaTime: Self.step)
        #expect(graph.activeStates.map(\.stateName) == expected)
    }

    /// The taker's condition reads a variable of its own file, set together with the event.
    @Test(arguments: [(true, ["Seat", "Grip"]), (false, ["Walk", "Bound"])])
    func anActiveMachineInAReferencedFileTakesTheEventFirst(armed: Bool, expected: [String]) {
        let graph = Self.graph(
            events: ["bind"], seat: .file("hands.hkx"), walk: .file("idles.hkx")
        )
        graph.references = BehaviorReferenceTable(
            graphs: ["idles.hkx": Self.bindGraph(), "hands.hkx": Self.handsGraph()]
        )
        graph.update(deltaTime: Self.step)
        graph.setVariable(.bool(armed), named: "bArmed")
        graph.raiseEvent(named: "bind")
        graph.update(deltaTime: Self.step)
        #expect(graph.activeStates.map(\.stateName) == expected)
    }

    /// Both states hold the same machine. It runs already, so its wildcard moves nothing.
    @Test func aWildcardOfAnActiveMachineIsSkipped() {
        let graph = Self.graph(events: ["bind"], seat: .arms, walk: .arms)
        graph.update(deltaTime: Self.step)
        #expect(graph.activeStates.map(\.stateName) == ["Seat", "Bound"])
        graph.raiseEvent(named: "bind")
        graph.update(deltaTime: Self.step)
        #expect(graph.activeStates.map(\.stateName) == ["Seat", "Bound"])
    }

    // MARK: - Graphs

    private enum Content {
        case file(String)
        /// A machine that leaves `Rest` for `Grip` on `bind`.
        case hands(takesBind: Bool)
        /// A machine that starts in `Bound` and has a global wildcard on `bind` to it.
        case arms
    }

    /// A top machine that starts in `Seat` and has no transition of its own. `bind` is event 0
    /// where the file declares it.
    private static func graph(
        events: [String], seat: Content?, walk: Content
    ) -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let states = [("Seat", seat), ("Walk", walk)].enumerated().map { index, entry in
            let generator = entry.1.map { add($0, to: &table) }
            return table.add(
                BehaviorStateMachineFixture.stateInfo(
                    BehaviorStateSpec(stateId: index, name: entry.0, generator: generator)
                ),
                at: 0x100 + index * 0x10
            )
        }
        let root = table.add(BehaviorStateMachineFixture.machine("top", states: states), at: 0x130)
        return BehaviorFixture.instance(
            root: root, table: table, data: BehaviorFixture.graphData(
                variables: [BehaviorVariableSpec("bArmed", .bool, 0)],
                events: events
            )
        )
    }

    private static func add(
        _ content: Content, to table: inout BehaviorObjectTable
    ) -> HKXPointerTarget {
        switch content {
        case let .file(name):
            table.add(
                HKBBehaviorReferenceGenerator(
                    node: BehaviorFixture.nodeHeader(name), behaviorName: name, unresolved: []
                ),
                at: name.hasPrefix("hands") ? 0x200 : 0x210
            )
        case let .hands(takesBind):
            addHands(to: &table, condition: takesBind ? "1" : "0")
        case .arms:
            addArms(to: &table, startStateId: 1)
        }
    }

    private static func addHands(
        to table: inout BehaviorObjectTable, condition: String
    ) -> HKXPointerTarget {
        let gate = table.add(BehaviorStateMachineFixture.condition(condition), at: 0x300)
        let grip = table.add(
            BehaviorStateMachineFixture.transitions([
                BehaviorTransitionSpec(eventId: 0, toStateId: 1, flags: 0, condition: gate)
            ]),
            at: 0x310
        )
        let rest = BehaviorStateSpec(stateId: 0, name: "Rest", transitions: grip)
        let states = [rest, BehaviorStateSpec(stateId: 1, name: "Grip")].enumerated().map {
            table.add(BehaviorStateMachineFixture.stateInfo($1), at: 0x320 + $0 * 0x10)
        }
        return table.add(BehaviorStateMachineFixture.machine("hands", states: states), at: 0x340)
    }

    private static func addArms(
        to table: inout BehaviorObjectTable, startStateId: Int
    ) -> HKXPointerTarget {
        let wildcards = table.add(
            BehaviorStateMachineFixture.transitions([
                BehaviorTransitionSpec(eventId: 0, toStateId: 1, flags: global)
            ]),
            at: 0x400
        )
        let states = ["Free", "Bound"].enumerated().map {
            table.add(
                BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(stateId: $0, name: $1)),
                at: 0x410 + $0 * 0x10
            )
        }
        return table.add(
            BehaviorStateMachineFixture.machine(
                "arms", states: states, startStateId: startStateId, wildcardTransitions: wildcards
            ),
            at: 0x430
        )
    }

    private static func bindGraph() -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let root = addArms(to: &table, startStateId: 0)
        return BehaviorFixture.instance(
            root: root, table: table, data: BehaviorFixture.graphData(events: ["bind"])
        )
    }

    /// The `hands` machine as a file of its own, which takes `bind` while `bArmed` is set.
    private static func handsGraph() -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let root = addHands(to: &table, condition: "bArmed == 1")
        return BehaviorFixture.instance(
            root: root, table: table, data: BehaviorFixture.graphData(
                variables: [BehaviorVariableSpec("bArmed", .bool, 0)],
                events: ["bind"]
            )
        )
    }
}
