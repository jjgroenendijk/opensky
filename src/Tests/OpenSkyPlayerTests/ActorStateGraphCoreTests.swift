// The actor-state graph inputs: the values written, and the state that the bridge reads
// back from a graph's tags.

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
import OpenSkyPhysics
@testable import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

struct ActorStateGraphCoreTests {
    @Test func theBridgeReportsTheGraphsDrunkTagThroughIState() {
        var table = BehaviorObjectTable()
        let binding = table.add(
            BehaviorFixture.bindingSet([BehaviorBindingSpec("iStateToSetAs", 1)]), at: 0x08
        )
        let root = table.add(
            BSiStateTaggingGenerator(
                node: BehaviorFixture.nodeHeader("MT_Drunk_iStateGen", bindingSet: binding),
                defaultGenerator: nil, stateToSetAs: 0, priority: 0, unresolved: []
            ),
            at: 0x10
        )
        let graph = BehaviorFixture.instance(
            root: root, table: table,
            data: BehaviorFixture.graphData(variables: [
                BehaviorVariableSpec(ActorStateGraphNames.state, .int32, 0),
                BehaviorVariableSpec(ActorGraphState.npcDrunk.variableName, .int32, 22)
            ])
        )
        let bridge = LocomotionBridge(configuration: .synthetic, graph: graph)
        _ = bridge.plan(LocomotionBridgeTests.state())
        #expect(bridge.actorState.isDrunk)
        #expect(graph.variable(named: ActorStateGraphNames.state) == .int(22))
    }

    @Test func theBridgeReportsTheGraphsShieldChargeTagThroughIState() {
        var table = BehaviorObjectTable()
        let binding = table.add(
            BehaviorFixture.bindingSet([BehaviorBindingSpec("iStateToSetAs", 2)]), at: 0x08
        )
        let root = table.add(
            BSiStateTaggingGenerator(
                node: BehaviorFixture.nodeHeader(
                    "BlockShieldCharge_iStateGen",
                    bindingSet: binding
                ),
                defaultGenerator: nil, stateToSetAs: 0, priority: 0, unresolved: []
            ),
            at: 0x10
        )
        let graph = BehaviorFixture.instance(
            root: root, table: table,
            data: BehaviorFixture.graphData(variables: [
                BehaviorVariableSpec(ActorStateGraphNames.state, .int32, 0),
                BehaviorVariableSpec(ActorGraphState.npcBlocking.variableName, .int32, 4),
                BehaviorVariableSpec(
                    ActorGraphState.npcBlockingShieldCharge.variableName,
                    .int32,
                    17
                )
            ])
        )
        let bridge = LocomotionBridge(configuration: .synthetic, graph: graph)
        _ = bridge.plan(LocomotionBridgeTests.state())
        #expect(bridge.actorState.taggedPerkState == .npcBlockingShieldCharge)
        #expect(graph.variable(named: ActorStateGraphNames.state) == .int(17))
    }

    @Test func writesCarryTheCameraAndTheKeys() {
        var inputs = ActorStateGraphInputs()
        inputs.setCamera(position: SIMD3(1, 2, 3), forward: SIMD3(0, 1, 0), pitch: 0.25)
        inputs.castingRight = true
        inputs.weight = 100
        inputs.wornWeaponAdjust = 0.5
        let writes = Dictionary(
            uniqueKeysWithValues: ActorStateGraphCore.writes(
                inputs, sprintAllowed: false, wantsBlock: true
            ).map { ($0.name, $0.value) }
        )
        #expect(writes[ActorStateGraphNames.cameraFromY] == .real(2))
        #expect(
            writes[ActorStateGraphNames.targetLocation]
                == .quad(SIMD4(1, 2 + ActorStateGraphInputs.lookDistance, 3, 0))
        )
        #expect(writes[ActorStateGraphNames.pitch] == .real(0.25))
        #expect(writes[ActorStateGraphNames.sprintOK] == .bool(false))
        #expect(writes[ActorStateGraphNames.wantBlock] == .int(1))
        #expect(writes[ActorStateGraphNames.wantCastRight] == .bool(true))
        #expect(writes[ActorStateGraphNames.inCastState] == .real(1))
        #expect(writes[ActorStateGraphNames.weaponAdjust] == .real(1))
        #expect(Set(writes.keys) == Set(ActorStateGraphNames.inputs))
    }

    /// A sheathed sword is no drawn weapon, so the selectors keep their unarmed child.
    @Test func equippedHandsCountOnlyWhileDrawn() {
        var inputs = ActorStateGraphInputs()
        inputs.rightHandType = 1
        inputs.leftHandType = 10
        inputs.heldRightHandType = 1
        inputs.heldLeftHandType = 10
        inputs.isBeastRace = true
        inputs.swimming = true
        func writes() -> [String: BehaviorVariableValue] {
            Dictionary(uniqueKeysWithValues: ActorStateGraphCore.writes(
                inputs, sprintAllowed: true, wantsBlock: false
            ).map { ($0.name, $0.value) })
        }
        #expect(writes()[ActorStateGraphNames.rightHandEquipped] == .int(0))
        inputs.weaponDrawn = true
        #expect(writes()[ActorStateGraphNames.rightHandEquipped] == .int(1))
        #expect(writes()[ActorStateGraphNames.leftHandEquipped] == .int(10))
        // An equipment change moves the type, not the drawn hands, until the next draw.
        inputs.rightHandType = 4
        #expect(writes()[ActorStateGraphNames.rightHandEquipped] == .int(1))
        #expect(writes()[ActorStateGraphNames.isBeastRace] == .bool(true))
        #expect(writes()[ActorStateGraphNames.getUpType] == .int(2))
        #expect(ActorStateGraphCore.getUpType(swimming: false) == 1)
    }

    /// A knocked-down NPC gets up as a swimmer only in water deep enough to start a swim.
    @Test func anNPCGetsUpSwimmingInDeepWaterOnly() {
        // 112 of 128 units under water is the 0.875 share.
        #expect(ActorStateGraphCore.getsUpSwimming(
            waterSurface: 112, rootHeight: 0, actorHeight: 128, groundBelow: 0
        ))
        #expect(!ActorStateGraphCore.getsUpSwimming(
            waterSurface: 40, rootHeight: 0, actorHeight: 128, groundBelow: 0
        ))
        #expect(!ActorStateGraphCore.getsUpSwimming(
            waterSurface: nil, rootHeight: 0, actorHeight: 128, groundBelow: 0
        ))
        // With water, no ground within half the height below the root counts as deep water.
        #expect(!ActorStateGraphCore.getsUpSwimming(
            waterSurface: nil, rootHeight: 0, actorHeight: 128, groundBelow: nil
        ))
        #expect(ActorStateGraphCore.getsUpSwimming(
            waterSurface: 10, rootHeight: 0, actorHeight: 128, groundBelow: nil
        ))
        #expect(ActorStateGraphCore.getsUpSwimming(
            waterSurface: 40, rootHeight: 0, actorHeight: 128, groundBelow: -80
        ))
    }

    @Test func thePlayerGetsTheReferenceGamesAttackTiming() {
        let writes = Dictionary(uniqueKeysWithValues: ActorStateGraphCore.writes(
            ActorStateGraphInputs(), sprintAllowed: true, wantsBlock: false
        ))
        #expect(writes[ActorStateGraphNames.attackPowerStartTime] == .real(0.366_666_7))
        #expect(writes[ActorStateGraphNames.attackIntroLength] == .real(0))
        #expect(writes[ActorStateGraphNames.attackComboStartFraction] == .real(0.5))
    }

    @Test func theGraphHearsAnAllowedSprintAndTheMovement() {
        var table = BehaviorObjectTable()
        let root = table.add(
            BehaviorFixture.clipGenerator("idle", animationName: "idle"), at: 0x10
        )
        let graph = BehaviorFixture.instance(
            root: root, table: table,
            data: BehaviorFixture.graphData(variables: [
                BehaviorVariableSpec(LocomotionGraphNames.syncIdleLocomotion, .int32, 0),
                BehaviorVariableSpec(ActorStateGraphNames.sprintOK, .bool, 1)
            ])
        )
        let bridge = LocomotionBridge(configuration: .synthetic, graph: graph)
        bridge.intent = LocomotionIntent(moveForward: 1, sprint: true)
        bridge.isSprintAllowed = false
        _ = bridge.plan(LocomotionBridgeTests.state())
        #expect(graph.variable(named: ActorStateGraphNames.sprintOK) == .bool(false))
        #expect(graph.variable(named: LocomotionGraphNames.syncIdleLocomotion) == .int(1))
        bridge.intent = .still
        _ = bridge.plan(LocomotionBridgeTests.state())
        #expect(graph.variable(named: LocomotionGraphNames.syncIdleLocomotion) == .int(0))
    }

    @Test func theStateNameIsTheConstantThatHoldsTheValue() {
        let constants: [ActorGraphState: Int32] = [.npc1HM: 6, .npcSprinting: 1]
        #expect(ActorStateGraphCore.stateName(of: 6, constants: constants) == "6 (NPC1HM)")
        #expect(ActorStateGraphCore.stateName(of: 40, constants: constants) == "40")
    }
}
