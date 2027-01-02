// What a dragon's grab does to its target: the kill and the joint
// (docs/skyrim/world/dragon-grab.md#the-events).

import Foundation
@testable import OpenSkyActorAdapters
import OpenSkyActorPresentation
import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyPhysics
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct DragonGrabAdapterTests {
    private static let dragon = ReferenceKey.generated(7)
    private static let victim = ReferenceKey.plugin(name: "base.esm", objectID: 0x50)
    private static let foot = "NPC RLegFoot"

    private let host = ActorHost()
    private let bridge = FakePapyrusWorldStateBridgePort()
    private let runtime = FakeRagdollRuntimePort()
    private let idles = FakeIdlePort.standing()

    init() {
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        host.fakeScripts.bridge = bridge
        host.fakeRagdoll.runtime = runtime
        host.fakeIdleWorld.idles = idles
        host.fakeCombatWorld.bodyPartNodeResult = "Spine"
        host.fakeEffectsWorld.effectBonesResult = [
            "npc rlegfoot": Self.moved(SIMD3(100, 0, 500)), "Spine": Self.moved(SIMD3(5, 6, 70))
        ]
    }

    private static func moved(_ offset: SIMD3<Float>) -> float4x4 {
        var matrix = matrix_identity_float4x4
        matrix.columns.3 = SIMD4(offset, 1)
        return matrix
    }

    private var flight: DragonFlightWorldAdapter {
        DragonFlightWorldAdapter(game: host, stage: nil)
    }

    private static func state() throws -> ReferenceState {
        var name = Data()
        name.appendUInt32(0x70)
        let fields = ESMFixture.field("NAME", name) + ESMFixture.field("DATA", Data(count: 24))
        let actor = try PlacedActor(record: ESMFixture.parseRecord(
            ESMFixture.record("ACHR", formID: 0x50, data: fields)
        ))
        return ReferenceState(baseline: RuntimeReferenceEntry(
            key: victim, formID: FormID(0x50), isPersistent: true, record: .actor(actor)
        ))
    }

    private func observe(dead: Bool) {
        host.fakeActorWorld.combatActorResult = CombatActorObservation(
            key: Self.victim, feet: SIMD3(1, 2, 3), isDead: dead
        )
        runtime.isDeadResult = dead
        runtime.ragdollsForConstraintResult = dead
    }

    @Test func theTargetsAimIsItsFlyGrabPart() throws {
        #expect(flight.grabTarget(Self.victim) == nil, "no such reference")
        bridge.referenceStateResult = try Self.state()
        observe(dead: false)
        #expect(flight.grabTarget(Self.victim)
            == DragonGrabTarget(feet: SIMD3(1, 2, 3), aim: SIMD3(5, 6, 70)))
        #expect(host.fakeCombatWorld.bodyPartNodeCalls.last?.type == 4)
        host.fakeCombatWorld.bodyPartNodeResult = nil
        host.fakeRagdoll.isDownedEssentialResult = true
        #expect(flight.grabTarget(Self.victim)
            == DragonGrabTarget(feet: SIMD3(1, 2, 3), aim: SIMD3(1, 2, 3), isDown: true))
        bridge.referenceStateResult?.enableState = ReferenceEnableState(isEnabled: false)
        #expect(flight.grabTarget(Self.victim) == nil)
    }

    @Test func theKillEndsADelayedOneAndNamesTheDragon() {
        flight.seizeGrabTarget(Self.victim, by: Self.dragon)
        #expect(bridge.updateScriptedStateCalls == [Self.victim])
        #expect(bridge.killActorCalls.map(\.key) == [Self.victim])
        #expect(bridge.killActorCalls.first?.killer == Self.dragon)
    }

    @Test func aDeadTargetHangsFromTheNodeAndIsReleased() throws {
        observe(dead: true)
        flight.carryGrabTarget(Self.victim, by: Self.dragon, node: Self.foot)
        let pin = try #require(runtime.addPinCalls.first)
        #expect(pin.point == SIMD3(100, 0, 500))
        #expect(pin.end.node == "Spine")
        #expect(pin.partner == PhysicsLinkEnd(reference: Self.dragon, node: Self.foot))
        flight.releaseGrabTarget(Self.victim, by: Self.dragon, node: Self.foot)
        #expect(runtime.removeConstraintsCalls.count == 1)
        #expect(runtime.removeConstraintsCalls.first?.second == pin.partner)
    }

    /// The joint connects the centres of the two bodies.
    @Test func theJointIsAtTheBodiesCentres() throws {
        observe(dead: true)
        // The fixture puts the centre of each body 30 units after the last one.
        let model = RagdollSkeletonFixture.model(boneNames: ["Root", Self.foot, "Spine"])
        let bones = try model.bodies.enumerated().map { index, body in
            try RagdollBoneDefinition(
                boneName: body.targetName ?? "", boneIndex: index,
                body: #require(DynamicBodyDefinition(
                    bodies: [body], referenceScale: 1, forcesSimulation: true
                )),
                bindBoneMatrix: Self.moved(SIMD3(20, 0, 0))
            )
        }
        host.fakeRagdoll.ragdollDefinitionResult = RagdollDefinition(bones: bones, joints: [])
        flight.carryGrabTarget(Self.victim, by: Self.dragon, node: Self.foot)
        let pin = try #require(runtime.addPinCalls.first)
        #expect(simd_distance(pin.point, SIMD3(110, 0, 500)) < 0.01)
        #expect(simd_distance(pin.end.offset, SIMD3(60, 0, 0)) < 0.01)
    }

    @Test func aLivingTargetAndAMissingNodeGetNoJoint() {
        observe(dead: false)
        flight.carryGrabTarget(Self.victim, by: Self.dragon, node: Self.foot)
        observe(dead: true)
        flight.carryGrabTarget(Self.victim, by: Self.dragon, node: "Tail")
        #expect(runtime.addPinCalls.isEmpty)
    }

    @Test func theClipsComeFromTheSequenceOfThePowerAttack() throws {
        let idle = { ResolvedFormID(plugin: "Base.esm", objectID: $0) }
        idles.sequenceClipsResult = [
            IdleSequenceClip(
                idle: idle(1), event: "Enter",
                travel: IdleClipTravel(travel: SIMD3(0, 1534, -1533), seconds: 1)
            ),
            IdleSequenceClip(idle: idle(2), event: "Action", travel: nil),
            IdleSequenceClip(idle: idle(3), event: "Exit", travel: nil)
        ]
        let clips = try #require(flight.grabClips(for: Self.dragon, target: Self.victim))
        #expect(clips.approach.clip.flatSpeed == 1534)
        #expect(clips.action.idle == idle(2))
        #expect(idles.sequenceClipsCalls.first?.action == "ActionRightPowerAttack")
        idles.sequenceClipsResult = []
        #expect(flight.grabClips(for: Self.dragon, target: Self.victim) == nil)
        idles.idlePassesResult = true
        #expect(flight.flightIdlePasses(idle(2), for: Self.dragon, target: Self.victim))
        #expect(!flight.grabClipIsTweening(Self.dragon))
    }
}
