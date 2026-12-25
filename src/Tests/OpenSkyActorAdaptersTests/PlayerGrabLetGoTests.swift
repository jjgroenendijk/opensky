// The grab of a living actor with the option on, and the contacts that end a hold.

@testable import OpenSkyActorAdapters
import OpenSkyEngineTesting
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkySessionTesting
import OpenSkyWorldInterface
import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PlayerGrabLetGoTests {
    private let host = ActorHost()
    private let session = FakeGameSessionPort()
    private static let held = ReferenceKey.generated(1)
    private static let other = ReferenceKey.generated(2)
    private static let actor = ReferenceKey.generated(9)
    private static let step: Float = 1.0 / 60

    init() {
        session.movementModeValue = .walk
        session.freeFlyCameraValue = FreeFlyCamera(position: .zero, yaw: 0, pitch: 0)
        session.walkController.capsuleValue = .standard
        host.gameSession = session
    }

    private func adapter(grabsLiving: Bool = false) -> PlayerGrabAdapter {
        PlayerGrabAdapter(game: host, stage: nil, settings: .vanilla, grabsLiving: grabsLiving)
    }

    /// A ball of mass 8 to hold, and another one of `mass` that it touches.
    private func placeBalls(otherMass mass: Float, layer: UInt8 = 4) {
        func ball(
            _ key: ReferenceKey,
            _ mass: Float,
            _ place: SIMD3<Float>
        ) -> DynamicBodyPlacement {
            DynamicBodyPlacement(
                key: key, reference: FormID(0x77),
                definition: DynamicBodyDefinition(
                    volumes: [.radial(first: .zero, second: .zero, radius: 10)], mass: mass,
                    collisionLayer: layer
                ),
                originPosition: place, orientation: .identityRotation
            )
        }
        var world = DynamicBodyWorld()
        world.setCell(.interior(FormID(0x10)), placements: [
            ball(Self.held, 8, SIMD3(100, 0, 0)), ball(Self.other, mass, SIMD3(100, 0, 20))
        ])
        world.bodies[0].touches = [DynamicBodyTouch(struck: .body(Self.other), speed: 0)]
        host.fakeStreamer.dynamicBodiesValue = world
    }

    @Test(arguments: [(Float(30), nil), (40, "heavy contact")] as [(Float, String?)])
    func aHeavyTouchingBodyEndsAHoldPastAShortStretch(mass: Float, reason: String?) {
        placeBalls(otherMass: mass)
        let grab = adapter()
        #expect(grab.grab(Self.held))
        grab.steer(delta: Self.step)
        #expect(grab.grabReadout.lastLetGo == nil, "the body is at the target")
        session.freeFlyCamera.yaw += 0.3
        grab.steer(delta: Self.step)
        #expect(grab.grabReadout.lastLetGo == reason)
    }

    @Test func thePlayerCannotLiftTheBodyUnderTheirFeet() {
        placeBalls(otherMass: 8, layer: 14)
        let grab = adapter()
        #expect(grab.grab(Self.held))
        session.walkController.feetPosition = SIMD3(100, 0, 10.2)
        grab.steer(delta: Self.step)
        #expect(grab.grabReadout.lastLetGo == "stood on")
    }

    @Test func aLivingActorIsHeldOnlyWithTheOptionAndStaysAnimated() throws {
        let runtime = FakeRagdollRuntimePort()
        runtime.worldValue = RagdollWorld()
        host.fakeRagdoll.runtime = runtime
        host.fakeStreamer.dynamicBodiesValue = DynamicBodyWorld()
        host.fakeStreamer.referenceEntryKeyResult = try RuntimeReferenceEntry(
            key: Self.actor, formID: FormID(0x1234), isPersistent: false,
            record: .actor(placedActor(position: SIMD3(80, 0, 0)))
        )
        host.fakeRagdoll.ragdollDefinitionResult = RagdollDefinition(
            bones: ["Root", "Hand"].enumerated().map { index, name in
                RagdollBoneDefinition(
                    boneName: name, boneIndex: index,
                    body: DynamicBodyDefinition(
                        volumes: [.radial(first: .zero, second: .zero, radius: 6)], mass: 4
                    ),
                    bindBoneMatrix: matrix_identity_float4x4
                )
            }, joints: []
        )
        host.poses[Self.actor] = [
            "Root": MatrixMath.translation(SIMD3(0, 0, 60)),
            "Hand": MatrixMath.translation(SIMD3(0, 30, 60))
        ]
        #expect(!adapter().grab(Self.actor))

        let grab = adapter(grabsLiving: true)
        #expect(grab.grab(Self.actor))
        #expect(grab.grabReadout.grabsLiving)
        #expect(grab.grabReadout.held == 0x1234)
        #expect(grab.grabReadout.body == 0)
        grab.steer(delta: Self.step)
        #expect(grab.grabReadout.phase == "holding")
        #expect(runtime.steerBodyCalls.isEmpty)
        session.freeFlyCamera.yaw += .pi
        grab.steer(delta: Self.step)
        #expect(grab.grabReadout.lastLetGo == "stretched")

        #expect(grab.grab(Self.actor))
        host.poses[Self.actor] = nil
        grab.steer(delta: Self.step)
        #expect(grab.grabReadout.lastLetGo == "gone")
    }
}
