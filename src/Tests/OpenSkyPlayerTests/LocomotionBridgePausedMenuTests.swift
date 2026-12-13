// The race menu steps the player's graph while the world is paused, with its own look target.
// Synthetic graph only, no install.

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
@testable import OpenSkyPlayer
import simd
import Testing

struct LocomotionBridgePausedMenuTests {
    private static func bridge() -> (LocomotionBridge, BehaviorGraphInstance) {
        let variables = [
            BehaviorVariableSpec(ActorStateGraphNames.headTracking, .bool, 0),
            BehaviorVariableSpec(ActorStateGraphNames.targetLocation, .vector4, 0),
            BehaviorVariableSpec("LookAtOnGain", .real, 0.3)
        ]
        var table = BehaviorObjectTable()
        let root = table.add(
            BehaviorFixture.clipGenerator("idle", animationName: "idle"), at: 0x10
        )
        let graph = BehaviorFixture.instance(
            root: root, table: table,
            data: BehaviorFixture.graphData(variables: variables, events: [])
        )
        return (LocomotionBridge(configuration: .synthetic, graph: graph), graph)
    }

    @Test
    func aPausedMenuStepWritesTheLookOverride() {
        let (bridge, graph) = Self.bridge()
        #expect(bridge.realVariable(named: "LookAtOnGain") == 0.3)
        #expect(bridge.realVariable(named: "Missing") == nil)
        bridge.lookTargetOverride = SIMD3(1, 2, 3)
        #expect(bridge.lookTargetOverride == SIMD3(1, 2, 3))
        let target = BehaviorVariableValue.quad(SIMD4(1, 2, 3, 0))
        bridge.advanceInPausedMenu(deltaTime: 0)
        #expect(
            graph.variable(named: ActorStateGraphNames.targetLocation) != target,
            "a zero step writes nothing"
        )
        bridge.advanceInPausedMenu(deltaTime: 1 / 60)
        #expect(graph.variable(named: ActorStateGraphNames.targetLocation) == target)
        bridge.write(.real(0.06), to: "LookAtOnGain")
        #expect(bridge.realVariable(named: "LookAtOnGain") == 0.06)
    }
}
