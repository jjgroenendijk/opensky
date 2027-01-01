// A character's graph files share one table of names: a file between two others need not
// declare a name for it to pass (docs/skyrim/animation/behavior-clips.md). No game assets.

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import Testing

/// The chain is `top` over `middle.hkx` over `bottom.hkx`, as `0_master.hkx` is over
/// `1hm_behavior.hkx` over `magicbehavior.hkx`. The middle file declares nothing.
struct BehaviorNameTableTests {
    private static let wish = BehaviorVariableSpec("bWish", .bool, 0)

    @Test func aVariableReachesTheGraphBelowAFileThatDoesNotDeclareIt() {
        let (top, bottom) = Self.chain(topVariables: [Self.wish])
        #expect(top.setVariable(.bool(true), named: "bWish"))
        top.update(deltaTime: 1 / 30)
        #expect(bottom.variables.value(of: "bWish") == .bool(true))
    }

    @Test func aValueABottomGraphWroteReachesTheTop() throws {
        let (top, bottom) = Self.chain(topVariables: [Self.wish])
        top.update(deltaTime: 1 / 30)
        let index = try #require(bottom.variables.index(of: "bWish"))
        bottom.links.parent?.takeWritten(.bool(true), named: "bWish")
        #expect(top.variables.value(of: "bWish") == .bool(true))
        top.update(deltaTime: 1 / 30)
        #expect(bottom.variables.value(at: index) == .bool(true))
    }

    @Test func aVariableOnlyTheBottomFileDeclaresIsSetByName() {
        let (top, bottom) = Self.chain(topVariables: [])
        #expect(!top.setVariable(.bool(true), named: "bNobody"))
        #expect(top.setVariable(.bool(true), named: "BWish"))
        #expect(top.variable(named: "bWish") == .bool(true))
        top.update(deltaTime: 1 / 30)
        #expect(bottom.variables.value(of: "bWish") == .bool(true))
        top.restoreVariables(top.variables)
        #expect(top.characterValue(of: "bWish") == nil)
    }

    @Test func anEventPassesAFileThatDoesNotDeclareItBothWays() {
        let (top, bottom) = Self.chain(topVariables: [])
        #expect(top.raiseEvent(named: "poke"))
        var heard: [String] = []
        for _ in 0 ..< 10 {
            let result = top.update(deltaTime: 1 / 30)
            heard += result.firedEvents.compactMap(\.name) + result.unboundEvents
        }
        #expect(bottom.activeStates.contains { $0.stateName == "Answered" })
        #expect(heard == ["poke", "pong"])
    }

    // MARK: - Graphs

    private static func chain(
        topVariables: [BehaviorVariableSpec]
    ) -> (top: BehaviorGraphInstance, bottom: BehaviorGraphInstance) {
        let bottom = BehaviorStateMachineFixture.answering("bottom", variables: [wish])
        let middle = reference(to: "bottom.hkx", variables: [], events: [])
        let top = reference(to: "middle.hkx", variables: topVariables, events: ["poke", "pong"])
        top.references = BehaviorReferenceTable(
            graphs: ["middle.hkx": middle, "bottom.hkx": bottom]
        )
        return (top, bottom)
    }

    private static func reference(
        to file: String, variables: [BehaviorVariableSpec], events: [String]
    ) -> BehaviorGraphInstance {
        var table = BehaviorObjectTable()
        let root = table.add(
            HKBBehaviorReferenceGenerator(
                node: BehaviorFixture.nodeHeader("reference"), behaviorName: file, unresolved: []
            ),
            at: 0x100
        )
        return BehaviorFixture.instance(
            root: root, table: table,
            data: BehaviorFixture.graphData(variables: variables, events: events)
        )
    }
}
