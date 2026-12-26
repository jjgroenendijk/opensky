// The `Decapitate` event: the throw of the head, its blood, and the cut of a model that
// loads again.

@testable import OpenSkyActorsInterface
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
struct DecapitationTests {
    private static let victim = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x201)
    private static let killer = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x202)

    private let world = FakeRagdollSessionWorld()
    private let store = WorldStateStore()

    init() {
        world.ragdollResidents = [
            RagdollResident(key: Self.victim, position: .zero),
            RagdollResident(key: Self.killer, position: .zero)
        ]
        world.severable = "Bone2"
        // `Bone1` is the parent of `Bone2`, straight below it.
        world.animatedBones = [
            "Bone1": MatrixMath.translation(SIMD3(0, 0, 100)),
            "Bone2": MatrixMath.translation(SIMD3(0, 0, 120))
        ]
    }

    private func coordinator() -> RagdollCoordinator {
        RagdollCoordinator(
            store: store, world: world,
            data: RagdollSessionData(loadDefinition: { _, _, _ in
                RagdollFixture.limb().definition
            })
        )
    }

    private func step(_ coordinator: RagdollCoordinator, weaponAt point: SIMD3<Float>) {
        world.bonesByActor[Self.killer] = ["Weapon": MatrixMath.translation(point)]
        _ = coordinator.advance(events: [], controls: RagdollGraphControls(), delta: 1 / 60)
    }

    @Test func theThrowGivesTheNeckAndTheWeaponTheSameWeight() throws {
        let launch = try #require(DecapitationLaunch.direction(
            neck: SIMD3(0, 0, 3), weapon: SIMD3(50, 0, 0)
        ))
        let half = Float(0.5).squareRoot()
        #expect(simd_distance(launch, SIMD3(half, 0, half)) < 1e-5)
        #expect(DecapitationLaunch.direction(neck: .zero, weapon: .zero) == nil)
    }

    @Test func aHeadFliesAlongTheNeckAndTheKillersWeapon() throws {
        let coordinator = coordinator()
        world.pairedKillers = [Self.victim: Self.killer]
        step(coordinator, weaponAt: SIMD3(0, 0, 90))
        step(coordinator, weaponAt: SIMD3(0, 8, 90))
        #expect(coordinator.decapitate(Self.victim))
        _ = coordinator.publishPoses()
        let velocity = try #require(coordinator.severedHeads[Self.victim]).body.linearVelocity
        #expect(abs(simd_length(velocity) - 250) < 0.01)
        #expect(abs(velocity.y - velocity.z) < 0.01)
        #expect(world.decapitations == [Self.victim])
    }

    @Test func withoutAKillerOnlyTheNeckCounts() throws {
        let coordinator = coordinator()
        #expect(coordinator.decapitate(Self.victim))
        _ = coordinator.publishPoses()
        let velocity = try #require(coordinator.severedHeads[Self.victim]).body.linearVelocity
        #expect(simd_distance(velocity, SIMD3(0, 0, 250)) < 0.01)
    }

    @Test func aHeadCutOnFurnitureOnlyDrops() throws {
        let coordinator = coordinator()
        world.onFurniture = [Self.victim]
        #expect(coordinator.decapitate(Self.victim))
        _ = coordinator.publishPoses()
        let head = try #require(coordinator.severedHeads[Self.victim])
        #expect(head.body.linearVelocity == .zero)
    }

    /// The rebuild of the cut body takes frames in which the clip goes on.
    @Test func aHeadStaysOnTheNeckUntilItIsDrawnApart() throws {
        let coordinator = coordinator()
        world.drawsSeveredHeads = false
        #expect(coordinator.decapitate(Self.victim))
        _ = coordinator.publishPoses()
        #expect(coordinator.severedHeads.isEmpty)
        #expect(world.decapitations.isEmpty)

        world.animatedBones["Bone2"] = MatrixMath.translation(SIMD3(0, 40, 60))
        world.drawsSeveredHeads = true
        _ = coordinator.publishPoses()
        let head = try #require(coordinator.severedHeads[Self.victim])
        #expect(simd_distance(head.restTransform.position, SIMD3(0, 40, 60)) < 0.01)
        #expect(abs(simd_length(head.body.angularVelocity) - 3.57) < 0.01)
        #expect(simd_length(simd_cross(
            head.body.angularVelocity, head.body.linearVelocity
        )) < 0.1, "it turns about the line of the throw")
        #expect(world.decapitations == [Self.victim])
    }

    @Test func aCutModelThatLoadsAgainBleedsButThrowsNothing() throws {
        let first = coordinator()
        #expect(first.decapitate(Self.victim))
        _ = first.publishPoses()
        let loaded = coordinator()
        _ = loaded.publishPoses()
        _ = loaded.publishPoses()
        #expect(world.decapitations == [Self.victim, Self.victim], "once more, not each frame")
        let head = try #require(loaded.severedHeads[Self.victim])
        #expect(head.body.linearVelocity == .zero)
    }
}
