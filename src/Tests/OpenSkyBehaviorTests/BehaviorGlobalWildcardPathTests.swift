// What a global wildcard does to the machines on its path: the first path is the only one, a
// selector does not move, and only the first active machine above makes a transition.
// See docs/skyrim/animation/behavior-state-machines.md#global-wildcards.

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import Testing

struct BehaviorGlobalWildcardPathTests {
    private static let step: Float = 1 / 30
    private static let events = ["bind", "grab", "left", "entered"]

    private enum EventID {
        static let bind = 0
        static let grab = 1
        static let left = 2
        static let entered = 3
    }

    /// Two states refer to one file, as the empty hands and the shield do for `mt_behavior.hkx`.
    /// The first one in the array is on the path, whichever is current.
    @Test(arguments: [0, 1])
    func theFirstStateThatLeadsToAFileIsOnThePath(current: Int) {
        let graph = Self.top(startStateId: current, holdsFile: true)
        graph.references = BehaviorReferenceTable(graphs: ["layers.hkx": Self.layersFile()])
        graph.update(deltaTime: Self.step)
        graph.raiseEvent(named: "bind")
        graph.update(deltaTime: Self.step)
        #expect(graph.activeStates.map(\.stateName) == ["First", "Rest"])
        #expect(graph.handledEvent(named: "bind") == true)
    }

    /// The selector hides the wildcard's machine. The machine above still leaves its state and
    /// enters it again, and the hidden machine starts in the target once the selector shows it.
    @Test func aHiddenMachineKeepsItsStartState() {
        let graph = Self.top()
        graph.update(deltaTime: Self.step)
        // An update reports the events of the one before it, so this one reports the start.
        graph.update(deltaTime: Self.step)
        graph.raiseEvent(named: "bind")
        var fired: [String] = []
        for _ in 0 ..< 3 {
            fired += graph.update(deltaTime: Self.step).firedEvents.compactMap(\.name)
        }
        #expect(graph.activeStates.map(\.stateName) == ["First", "Rest"])
        #expect(fired.filter { $0 == "left" || $0 == "entered" } == ["left", "entered"])
        graph.setVariable(.int(1), named: "iShown")
        graph.update(deltaTime: Self.step)
        #expect(graph.activeStates.map(\.stateName) == ["First", "Bound"])
        graph.setVariable(.int(0), named: "iShown")
        graph.update(deltaTime: Self.step)
        graph.setVariable(.int(1), named: "iShown")
        graph.update(deltaTime: Self.step)
        #expect(graph.activeStates.map(\.stateName) == ["First", "Free"], "used once")
    }

    /// Only an effect that resets starts the contents of the state anew.
    @Test(arguments: [(0, "Grip"), (2, "Rest")])
    func theEffectDecidesAboutTheContents(mode: Int, hands: String) {
        let graph = Self.top(selfTransitionMode: mode)
        graph.update(deltaTime: Self.step)
        graph.raiseEvent(named: "grab")
        graph.update(deltaTime: Self.step)
        #expect(graph.activeStates.map(\.stateName) == ["First", "Grip"])
        graph.raiseEvent(named: "bind")
        graph.update(deltaTime: Self.step)
        #expect(graph.activeStates.map(\.stateName) == ["First", hands])
    }

    // MARK: - Graphs

    /// A machine whose states hold the layers. It has no transition of its own.
    private static func top(
        startStateId: Int = 0, selfTransitionMode: Int = 0, holdsFile: Bool = false
    ) -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let content = holdsFile
            ? table.add(
                HKBBehaviorReferenceGenerator(
                    node: BehaviorFixture.nodeHeader("layers"), behaviorName: "layers.hkx",
                    unresolved: []
                ),
                at: 0x100
            )
            : addLayers(to: &table, selfTransitionMode: selfTransitionMode)
        let enter = table.add(
            BehaviorStateMachineFixture.notifyEvents([EventID.entered]), at: 0x110
        )
        let exit = table.add(BehaviorStateMachineFixture.notifyEvents([EventID.left]), at: 0x120)
        let states = ["First", "Second"].enumerated().map {
            table.add(
                BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
                    stateId: $0, name: $1, generator: content,
                    enterNotifyEvents: enter, exitNotifyEvents: exit
                )),
                at: 0x130 + $0 * 0x10
            )
        }
        let root = table.add(
            BehaviorStateMachineFixture.machine("top", states: states, startStateId: startStateId),
            at: 0x150
        )
        return instance(root: root, table: table)
    }

    private static func layersFile() -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let root = addLayers(to: &table, selfTransitionMode: 0)
        return instance(root: root, table: table)
    }

    private static func instance(
        root: HKXPointerTarget, table: BehaviorObjectTable
    ) -> BehaviorGraphInstance {
        BehaviorFixture.instance(
            root: root, table: table, data: BehaviorFixture.graphData(
                variables: [BehaviorVariableSpec("iShown", .int32, 0)], events: events
            )
        )
    }

    /// A selector on `iShown` with two machines: hands that go from `Rest` to `Grip` on `grab`,
    /// and arms with a global wildcard on `bind` from `Free` to `Bound`.
    private static func addLayers(
        to table: inout BehaviorObjectTable, selfTransitionMode: Int
    ) -> HKXPointerTarget {
        let grip = table.add(
            BehaviorStateMachineFixture.transitions([
                BehaviorTransitionSpec(eventId: EventID.grab, toStateId: 1, flags: 0)
            ]),
            at: 0x200
        )
        let effect = table.add(
            BehaviorStateMachineFixture.blendingEffect(
                duration: 0, selfTransitionMode: selfTransitionMode
            ),
            at: 0x210
        )
        let wildcards = table.add(
            BehaviorStateMachineFixture.transitions([
                BehaviorTransitionSpec(
                    eventId: EventID.bind, toStateId: 1,
                    flags: BehaviorTransitionFlag.globalWildcard, effect: effect
                )
            ]),
            at: 0x220
        )
        let hands = addMachine(["Rest", "Grip"], own: grip, to: &table, at: 0x300)
        let arms = addMachine(["Free", "Bound"], wildcards: wildcards, to: &table, at: 0x400)
        let binding = table.add(
            BehaviorFixture.bindingSet([BehaviorBindingSpec("m_selectedGeneratorIndex", 0)]),
            at: 0x230
        )
        return table.add(
            BehaviorFixture.selector("layers", generators: [hands, arms], bindingSet: binding),
            at: 0x240
        )
    }

    private static func addMachine(
        _ names: [String], own: HKXPointerTarget? = nil, wildcards: HKXPointerTarget? = nil,
        to table: inout BehaviorObjectTable, at address: Int
    ) -> HKXPointerTarget {
        let states = names.enumerated().map {
            table.add(
                BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
                    stateId: $0, name: $1, transitions: $0 == 0 ? own : nil
                )),
                at: address + $0 * 0x10
            )
        }
        return table.add(
            BehaviorStateMachineFixture.machine(
                names[0], states: states, wildcardTransitions: wildcards
            ),
            at: address + 0x20
        )
    }
}
