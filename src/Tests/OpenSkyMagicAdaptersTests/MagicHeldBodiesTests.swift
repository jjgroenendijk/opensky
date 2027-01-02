// Telekinesis and Grab Actor over the loaded bodies: what a dual cast takes along, what the
// ray skips, and how an actor hangs and is thrown.

import OpenSkyActorsInterface
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagic
@testable import OpenSkyMagicAdapters
@testable import OpenSkyPhysics
import OpenSkySessionTesting
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct MagicHeldBodiesTests {
    private static let actor = ReferenceKey.plugin(name: "base.esm", objectID: 0x20)
    private static let ray = MagicAimRay(origin: .zero, direction: SIMD3(1, 0, 0))

    private let host = MagicHost()
    private let runtime = FakeRagdollRuntimePort()
    private var bodies: MagicHeldBodiesAdapter {
        MagicHeldBodiesAdapter(game: host)
    }

    private static func definition(mass: Float) -> DynamicBodyDefinition {
        DynamicBodyDefinition(
            volumes: [.radial(first: .zero, second: .zero, radius: 5)], mass: mass,
            collisionLayer: DynamicBodyDefinition.clutterLayer
        )
    }

    /// Clutter in a row along X, 20 units apart from 50 on.
    private func placeRow(_ count: Int) {
        var world = DynamicBodyWorld()
        world.setCell(.interior(FormID(0x10)), placements: (0 ..< count).map { index in
            DynamicBodyPlacement(
                key: .generated(UInt64(index + 1)), reference: FormID(0x70 + UInt32(index)),
                definition: Self.definition(mass: 5),
                originPosition: SIMD3(50 + Float(index) * 20, 0, 0),
                orientation: .identityRotation
            )
        })
        host.fakeStreamer.dynamicBodiesValue = world
    }

    /// A ragdoll of one body for each `bones` entry, the last one the heaviest.
    private func ragdoll(bones: [String]) {
        let definitions = bones.enumerated().map { index, name in
            RagdollBoneDefinition(
                boneName: name, boneIndex: index,
                body: Self.definition(mass: Float(index + 1)),
                bindBoneMatrix: matrix_identity_float4x4
            )
        }
        let instance = RagdollInstance(
            definition: RagdollDefinition(bones: definitions, joints: []),
            bodies: definitions.enumerated().map { index, bone in
                DynamicBody(
                    key: Self.actor, reference: FormID(0x20), cell: .interior(FormID(0x10)),
                    definition: bone.body, originPosition: SIMD3(Float(index), 0, 0),
                    orientation: .identityRotation
                )
            }
        )
        var world = RagdollWorld()
        world.add(instance, for: Self.actor, in: .interior(FormID(0x10)))
        runtime.worldValue = world
        runtime.ragdollsForConstraintResult = true
        host.fakeRagdoll.runtime = runtime
    }

    /// The second object is 20 units off, inside 17.5 plus its own 5; the third is not.
    @Test func aDualCastTakesTheObjectsAroundTheFirst() {
        placeRow(3)
        #expect(bodies.telekinesisTargets(along: Self.ray, within: 500, limit: 1)
            == [MagicHeldObject(.generated(1))])
        #expect(bodies.telekinesisTargets(along: Self.ray, within: 500, limit: 4)
            == [MagicHeldObject(.generated(1)), MagicHeldObject(.generated(2))])
    }

    /// The ray meets the second body of an object, and another object has its heaviest last.
    @Test func theSpringTakesTheBodyOfEachObject() throws {
        func part(
            _ index: Int, of key: UInt64, mass: Float, at place: SIMD3<Float>
        ) -> DynamicBodyPlacement {
            var body = Self.definition(mass: mass)
            body.isComplex = key == 1
            var placement = DynamicBodyPlacement(
                key: .generated(key), reference: FormID(0x70 + UInt32(key)), definition: body,
                originPosition: place, orientation: .identityRotation
            )
            placement.part = DynamicBodyPart(index: index, node: "part\(index)")
            return placement
        }
        var world = DynamicBodyWorld()
        world.setCell(.interior(FormID(0x10)), placements: [
            part(0, of: 1, mass: 9, at: SIMD3(50, 0, 40)),
            part(1, of: 1, mass: 3, at: SIMD3(50, 0, 0)),
            part(0, of: 2, mass: 1, at: SIMD3(50, 20, 0)),
            part(1, of: 2, mass: 4, at: SIMD3(50, 20, 15))
        ])
        host.fakeStreamer.dynamicBodiesValue = world
        let held = bodies.telekinesisTargets(along: Self.ray, within: 500, limit: 4)
        #expect(held == [
            MagicHeldObject(.generated(1), part: 1), MagicHeldObject(.generated(2), part: 1)
        ])
        let first = try #require(bodies.heldBody(held[0]))
        #expect(first.mass == 3)
        #expect(first.isComplex)
        bodies.pushBody(held[0], impulse: SIMD3(0, 0, 30))
        let pushed = host.fakeStreamer.dynamicBodies.body(for: .generated(1), part: 1)
        #expect(pushed?.linearVelocity == SIMD3(0, 0, 10))
    }

    @Test func theRayPassesTheHeldObjects() {
        placeRow(1)
        #expect(bodies.nearestHit(along: Self.ray, within: 90, ignoring: [.generated(1)]) == nil)
        let call = host.fakeStreamer.collision.nearestHitPastBodiesCalls.last
        #expect(call?.ignored == [FormID(0x70)])
        #expect(call?.ray.maximumDistance == 90)
    }

    @Test func whatThePlayerHoldsByHandIsLetGo() {
        host.fakePlayerGrab.grabReadout = PlayerGrabReadout(isEnabled: true, phase: "idle")
        #expect(!bodies.playerHandHolds)
        host.fakePlayerGrab.grabReadout.held = 0x70
        #expect(bodies.playerHandHolds)
        bodies.emptyPlayerHand()
        #expect(host.fakePlayerGrab.letGoCallCount == 1)
    }

    @Test func anActorHangsFromItsChest() {
        ragdoll(bones: ["NPC Pelvis [Pelv]", MagicHeldBodiesAdapter.chestNode, "NPC Head [Head]"])
        #expect(bodies.hangActor(Self.actor) == .limp)
        #expect(bodies.heldBody(MagicHeldObject(Self.actor))?.mass == 2)
        #expect(runtime.scaleGravityCalls.last?.scale == 0)
        bodies.steerHungActor(Self.actor, velocity: SIMD3(1, 2, 3))
        #expect(runtime.steerBodyCalls.map(\.index) == [1])
        #expect(host.fakeRagdoll.collapseCalls.isEmpty)
    }

    @Test func aSkeletonWithNeitherNodeHangsFromItsHeaviestBody() {
        ragdoll(bones: ["Tail", "Body"])
        #expect(bodies.hangActor(Self.actor) == .limp)
        #expect(bodies.heldBody(MagicHeldObject(Self.actor))?.mass == 2)
    }

    @Test func anActorWithoutARagdollCannotHang() {
        host.fakeRagdoll.runtime = runtime
        #expect(bodies.hangActor(Self.actor) == .refused)
        #expect(host.fakeRagdoll.collapseCalls.map(\.key) == [Self.actor])
        #expect(runtime.scaleGravityCalls.isEmpty)
    }

    @Test func aThrownActorGetsItsWeightBackAndIsAttacked() {
        host.fakeRagdoll.runtime = runtime
        bodies.throwActor(Self.actor, from: .player, force: 15)
        #expect(runtime.scaleGravityCalls.last?.scale == 1)
        #expect(host.fakeEffectsWorld.knockDownActorCalls.map(\.magnitude) == [15])
        #expect(host.fakeEffectsWorld.noteAttackCalls.map(\.cause) == [.player])
    }

    @Test func aRestrainedActorIsHeldOnItsFeet() {
        host.fakeRagdoll.runtime = runtime
        host.fakeEffectsWorld.isRestrainedResult = true
        #expect(bodies.hangActor(Self.actor) == .upright)
        #expect(host.fakeRagdoll.collapseCalls.isEmpty)
    }

    @Test func aDeadActorIsNeitherPushedNorAttacked() {
        host.fakeRagdoll.runtime = runtime
        host.fakeWorldState.componentResult = ActorDeathState(isDead: true)
        bodies.throwActor(Self.actor, from: .player, force: 15)
        #expect(runtime.scaleGravityCalls.last?.scale == 1)
        #expect(host.fakeEffectsWorld.knockDownActorCalls.isEmpty)
        #expect(host.fakeEffectsWorld.noteAttackCalls.isEmpty)
    }
}
