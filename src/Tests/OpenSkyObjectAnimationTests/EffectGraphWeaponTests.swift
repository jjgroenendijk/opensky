import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyFormatsAnimation
@testable import OpenSkyObjectAnimation
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct EffectGraphWeaponTests {
    private typealias Fixture = EffectGraphFixture

    private static func pose(x: Float) -> HKABonePose {
        HKABonePose(
            translation: SIMD3(x, 0, 0), rotation: simd_quatf(ix: 0, iy: 0, iz: 0, r: 1),
            scale: .one
        )
    }

    @Test func aBowGraphHearsItsActorAndBendsTheModel() {
        let bow = AttachedSubGraph(
            id: .weapon(Fixture.caster, model: "bow.nif"), anchor: .actor(Fixture.caster),
            name: "bow.nif", modelPath: "bow.nif"
        )
        let limbs = BehaviorSkeleton(
            referencePose: [Self.pose(x: 0)], boneNames: ["Bow_MidBone"]
        )
        let graph = BehaviorStateMachineFixture.waitAndFire(events: ["BowDraw"], skeleton: limbs)
        let (effects, world) = Fixture.running([(bow, graph)])
        effects.deliver("BowDraw", from: Fixture.caster)
        effects.tick(deltaTime: 0.1)
        #expect(effects.rows.first?.activeState == "Fire")
        effects.running[bow.id]?.bones = effects.running[bow.id]?.instance.skeleton
            .boneNames.map { _ in Self.pose(x: 2) } ?? []
        effects.poseWeapons(world)
        #expect(world.bent[Fixture.other] == nil)
        #expect(world.bent[Fixture.caster]?.isEmpty == false)
    }

    @Test func aBoneIsPlacedFromTheRootOfTheModel() {
        let skeleton = BehaviorSkeleton(
            referencePose: [Self.pose(x: 0), Self.pose(x: 0)], parentIndices: [-1, 0],
            boneNames: ["Bow_MidBone", "Bow_LoBone1"]
        )
        let places = EffectGraphCoordinator.modelPlaces(
            of: [Self.pose(x: 1), Self.pose(x: 12)], in: skeleton
        )
        #expect(places["Bow_MidBone"]?.columns.3.x == 1)
        #expect(places["Bow_LoBone1"]?.columns.3.x == 13)
    }
}
