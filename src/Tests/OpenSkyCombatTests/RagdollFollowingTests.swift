// A dying actor stops, and its place then follows its ragdoll
// (docs/skyrim/physics/ragdoll.md#where-a-ragdoll-is).

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyPhysics
@testable import OpenSkyWorldState
import simd
import Testing

@MainActor
struct RagdollFollowingTests {
    private static let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x101)

    private static func coordinator(_ world: FakeRagdollSessionWorld) -> RagdollCoordinator {
        world.ragdollResidents = [RagdollResident(key: actor, position: .zero)]
        return RagdollCoordinator(
            store: WorldStateStore(), world: world,
            data: RagdollSessionData(loadDefinition: { _, _, _ in
                RagdollFixture.limb().definition
            })
        )
    }

    private static func step(
        _ coordinator: RagdollCoordinator, _ delta: Float = 1 / 60
    ) -> [RagdollCommand] {
        coordinator.advance(events: [], controls: RagdollGraphControls(), delta: delta)
    }

    private static func places(_ commands: [RagdollCommand]) -> [RagdollBodyPlace] {
        commands.compactMap {
            if case .followBody(actor, let place) = $0 {
                place
            } else {
                nil
            }
        }
    }

    @Test func aKilledActorStopsAndItsBodiesDriftOn() throws {
        let world = FakeRagdollSessionWorld()
        let coordinator = Self.coordinator(world)
        world.zeroHealth = [Self.actor]
        let commands = Self.step(coordinator)
        #expect(world.haltedActors == [Self.actor])
        let instance = try #require(coordinator.runtime?.world.instance(for: Self.actor))
        #expect(instance.bodies.allSatisfy { abs($0.linearVelocity.y - 35) < 1 })
        let root = try #require(instance.rootPose)
        #expect(Self.places(commands).map(\.position) == [root.position])
        _ = Self.step(coordinator)
        #expect(world.haltedActors == [Self.actor], "a dead actor dies once")
    }

    @Test func aBodyIsFollowedUntilItRests() {
        let world = FakeRagdollSessionWorld()
        world.ragdollStepWorld = RagdollFixture.floorWorld()
        // Along the bones; sideways the limb would roll like a log for half a minute.
        world.dyingDirection = SIMD3(1, 0, 0)
        let coordinator = Self.coordinator(world)
        world.zeroHealth = [Self.actor]
        let places = (0 ..< 400).flatMap { _ in
            Self.places(Self.step(coordinator, PhysicsStep.fixedTimeStep * 8))
        }
        #expect(places.count > 10)
        #expect(places.filter(\.isAtRest).count == 1)
        #expect(places.last?.isAtRest == true)
        #expect(places.last.map { $0.position.z < 60 } == true, "it fell from 120")
    }

    @Test func anActorOnItsWayUpIsNotFollowed() {
        let coordinator = Self.coordinator(FakeRagdollSessionWorld())
        #expect(coordinator.knockDown(Self.actor, from: .zero, magnitude: 10, downTime: 1))
        #expect(!Self.places(Self.step(coordinator)).isEmpty)
        #expect(Self.places(Self.step(coordinator, 1)).isEmpty)
        #expect(coordinator.knockdowns.isGettingUp(Self.actor))
    }

    /// The actor's place jumps to its pelvis, and the drawn pose must not jump along.
    @Test func theFallStartsWhereTheActorStood() throws {
        let definition = RagdollFixture.limb().definition
        let pose = (0 ..< 3).map { MatrixMath.translation(SIMD3(Float($0) * 24, 0, 69)) }
        let instance = try #require(RagdollInstance(
            definition: definition, animatedBoneMatrices: pose,
            actorToWorld: matrix_identity_float4x4, blendDuration: 0.5,
            cell: FakeRagdollSessionWorld.cell, actor: FormID(0x101), key: Self.actor
        ))
        let place = MatrixMath.translation(SIMD3(0, 0, 69))
        let bones = instance.blendedBoneMatrices(
            animated: ["Bone0": pose[0]], worldToActor: place.inverse
        )
        let drawn = try #require(bones["Bone0"])
        #expect(simd_length((place * drawn).columns.3 - SIMD4(0, 0, 69, 1)) < 0.01)
    }
}
