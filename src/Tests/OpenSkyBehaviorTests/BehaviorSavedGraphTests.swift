// A graph goes on from the state of another one: its machines, blends, clip times, modifier
// flags, and variables (docs/skyrim/animation/idle-runtime.md#what-a-save-keeps).

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import OpenSkyGameData
import Testing

struct BehaviorSavedGraphTests {
    private static let step: Float = 0.1
    private static let variables = [
        BehaviorVariableSpec("Speed", .real, 5), BehaviorVariableSpec("iState", .int32, 3)
    ]

    /// "Left" and "Right" play a clip that moves bone 1; "go" crossfades for a second.
    private static func table() -> (table: BehaviorObjectTable, root: HKXPointerTarget) {
        var table = BehaviorObjectTable()
        let effect = table.add(
            BehaviorStateMachineFixture.blendingEffect(duration: 1), at: 0x90
        )
        let left = table.add(
            BehaviorFixture.clipGenerator("Clip", animationName: "left"), at: 0x100
        )
        let right = table.add(
            BehaviorFixture.clipGenerator("Clip", animationName: "right"), at: 0x110
        )
        let go = table.add(BehaviorStateMachineFixture.transitions([
            BehaviorTransitionSpec(eventId: 0, toStateId: 1, effect: effect)
        ]), at: 0x200)
        let states = [
            table.add(BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
                stateId: 0, name: "Left", generator: left, transitions: go
            )), at: 0x400),
            table.add(BehaviorStateMachineFixture.stateInfo(BehaviorStateSpec(
                stateId: 1, name: "Right", generator: right
            )), at: 0x410)
        ]
        let root = table.add(
            BehaviorStateMachineFixture.machine("Machine", states: states), at: 0x500
        )
        return (table, root)
    }

    private static func instance() throws -> BehaviorGraphInstance {
        let (table, root) = table()
        return try BehaviorFixture.instance(
            root: root, table: table,
            data: BehaviorFixture.graphData(variables: variables, events: ["go"]),
            clips: BehaviorClipTable(byName: [
                "left": BehaviorFixture.splineClip(), "right": BehaviorFixture.splineClip()
            ])
        )
    }

    /// The saved graph is two steps into its crossfade.
    private static func blending() throws -> BehaviorGraphInstance {
        let graph = try instance()
        for _ in 0 ..< 3 {
            graph.update(deltaTime: step)
        }
        graph.raiseEvent(named: "go")
        graph.update(deltaTime: step)
        graph.update(deltaTime: step)
        return graph
    }

    @Test func aGraphGoesOnInTheMiddleOfABlend() throws {
        let first = try Self.blending()
        first.setVariable(.real(120), named: "Speed")
        let saved = try #require(first.savedState)
        #expect(saved.machines.map(\.currentStateId) == [1])
        #expect(saved.machines.first?.blends.map(\.fromStateId) == [0])
        #expect(saved.clips.map(\.node.ordinal) == [0, 1], "both clips share one name")

        let second = try Self.instance()
        second.restore(saved)
        #expect(second.savedState == saved)
        #expect(second.variables.value(of: "Speed") == .real(120))
        for _ in 0 ..< 12 {
            let (one, two) = (
                first.update(deltaTime: Self.step), second.update(deltaTime: Self.step)
            )
            #expect(one.bones[1].translation.x == two.bones[1].translation.x)
            #expect(one.firedEvents.map(\.name) == two.firedEvents.map(\.name))
        }
        #expect(first.activeStates == second.activeStates)
    }

    @Test func aRestoreEndsWhatTheGraphDidBefore() throws {
        let still = try Self.instance()
        still.update(deltaTime: Self.step)
        let saved = try #require(still.savedState)
        let graph = try Self.blending()
        graph.setVariable(.int(9), named: "iState")
        graph.restore(saved)
        #expect(graph.savedState == saved)
        #expect(graph.variables.value(of: "iState") == .int(3))
    }

    /// A name the file no longer has is ignored, and what the save does not have starts anew.
    @Test func onlyWhatStillFitsComesBack() throws {
        let graph = try Self.instance()
        var saved = BehaviorSavedGraph()
        saved.variables = [
            .init(name: "Gone", value: .int(1)),
            .init(name: "SPEED", value: .real(7))
        ]
        saved.clips = [.init(
            node: .init(name: "gone"), localTime: 0.5, phase: 0.5, playsBack: false, cycleCount: 0
        )]
        saved.machines = [.init(
            node: .init(name: "machine"), currentStateId: 8, previousStateId: -1,
            hasSentExit: false, blends: []
        )]
        graph.restore(saved)
        #expect(graph.variables.value(of: "speed") == .real(7))
        #expect(graph.variables.value(of: "iState") == .int(3))
        graph.update(deltaTime: Self.step)
        #expect(graph.activeStates.map(\.stateName) == ["Left"])
    }

    @Test func theFirstUpdateWaitsForTheClips() throws {
        let saved = try #require(Self.blending().savedState)
        let hold = BehaviorClipHold(.loading)
        let (table, root) = Self.table()
        let graph = BehaviorFixture.instance(
            root: root, table: table, data: BehaviorFixture.graphData(events: ["go"]),
            clips: HeldClipSource(hold: hold)
        )
        graph.restore(saved)
        #expect(graph.update(deltaTime: Self.step).bones.isEmpty)
        #expect(graph.savedState?.clips == saved.clips, "no time went by")
        hold.state = try .loaded(BehaviorFixture.splineClip())
        #expect(!graph.update(deltaTime: Self.step).bones.isEmpty)
    }

    @Test func aReferencedGraphComesBackWithItsParent() throws {
        func parent() throws -> (graph: BehaviorGraphInstance, child: BehaviorGraphInstance) {
            var table = BehaviorObjectTable()
            let root = table.add(HKBBehaviorReferenceGenerator(
                node: BehaviorFixture.nodeHeader("reference"), behaviorName: "child.hkx",
                unresolved: []
            ), at: 0x100)
            let child = try Self.instance()
            let graph = BehaviorFixture.instance(
                root: root, table: table, data: BehaviorFixture.graphData(
                    variables: [BehaviorVariableSpec("Speed", .real, 1)], events: ["go"]
                )
            )
            graph.references = BehaviorReferenceTable(graphs: ["child.hkx": child])
            return (graph, child)
        }
        let (first, _) = try parent()
        first.update(deltaTime: Self.step)
        first.raiseEvent(named: "go")
        for _ in 0 ..< 3 {
            first.update(deltaTime: Self.step)
        }
        let saved = try #require(first.savedState)
        #expect(saved.children.map(\.file) == ["child.hkx"])
        #expect(saved.children.first?.variables.map(\.name) == ["iState"], "the parent has Speed")

        let (second, child) = try parent()
        second.restore(saved)
        #expect(child.isActive)
        #expect(second.savedState == saved)
        second.update(deltaTime: Self.step)
        #expect(second.activeStates.map(\.stateName) == ["Right"])
    }

    @Test func anEventDrivenModifierKeepsItsFlag() throws {
        func instance() -> BehaviorGraphInstance {
            var table = BehaviorObjectTable()
            let clip = table.add(
                BehaviorFixture.clipGenerator("clip", animationName: "left"), at: 0x100
            )
            let driven = table.add(HKBEventDrivenModifier(
                modifier: BehaviorFixture.modifierHeader("Driven"), wrapped: nil,
                activateEventId: 0, deactivateEventId: 1, activeByDefault: false, unresolved: []
            ), at: 0x110)
            let root = table.add(
                BehaviorFixture.modifierGenerator("root", modifier: driven, generator: clip),
                at: 0x120
            )
            return BehaviorFixture.instance(
                root: root, table: table, data: BehaviorFixture.graphData(events: ["On", "Off"]),
                clips: BehaviorFixture.staticClipPair(left: 0, right: 10)
            )
        }
        let first = instance()
        first.raiseEvent(named: "On")
        first.update(deltaTime: Self.step)
        let saved = try #require(first.savedState)
        #expect(saved.modifiers == [.init(node: .init(name: "driven"), isOn: true, values: [])])
        let second = instance()
        second.restore(saved)
        second.update(deltaTime: Self.step)
        #expect(second.savedState?.modifiers == saved.modifiers)
    }

    @Test func aGraphThatDoesNotRunHasNoState() throws {
        #expect(try Self.instance().savedState == nil)
    }
}

/// Answers every name with one hold, which the test loads.
nonisolated private struct HeldClipSource: BehaviorClipSource {
    let hold: BehaviorClipHold

    func clip(named _: String?, bindingIndex _: Int) -> (any BehaviorClip)? {
        hold.clip
    }

    func isLoading(named _: String?, bindingIndex _: Int) -> Bool {
        hold.isLoading
    }

    func hold(
        named _: String?, bindingIndex _: Int, priority _: AssetLoadPriority
    ) -> BehaviorClipHold {
        hold
    }
}
