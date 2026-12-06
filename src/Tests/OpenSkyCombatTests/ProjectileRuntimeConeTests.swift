// A cone hits each actor it touches once and flies on. A hit needs a clear line from
// where the cone was launched, and only a placed object's collision blocks that line.

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

extension ProjectileRuntimeTests {
    private static let near = ReferenceKey.generated(7)
    private static let far = ReferenceKey.generated(8)

    /// Two actors on the cone's path, 300 and 600 units out, and a cone launched at them.
    private static func coneAtTwoActors(wall: FakeProjectileWorld.Wall?) -> FakeProjectileWorld {
        let world = FakeProjectileWorld()
        world.targets = [
            MeleeTarget(key: near, feet: SIMD3(300, 0, -64)),
            MeleeTarget(key: far, feet: SIMD3(600, 0, -64))
        ]
        world.wall = wall
        let runtime = runtime(world: world)
        var profile = flatProfile()
        profile.isCone = true
        runtime.fire(shot(profile: profile))
        advance(runtime, seconds: 1)
        #expect(runtime.live.count == 1)
        return world
    }

    @Test func aConeHitsEachActorOnceAndFliesOn() {
        let world = Self.coneAtTwoActors(wall: nil)
        #expect(Set(world.damage.keys) == [Self.near, Self.far])
    }

    /// The cone passes through the wall, but no line from its launch point reaches the
    /// actor behind it.
    @Test func aConeMissesAnActorBehindAWall() {
        let world = Self.coneAtTwoActors(
            wall: FakeProjectileWorld.Wall(x: 450, reference: FormID(0x0002_0000))
        )
        #expect(Set(world.damage.keys) == [Self.near])
    }

    /// Collision that no placed object owns does not block the line.
    @Test func collisionWithNoOwnerDoesNotBlockTheLine() {
        let world = Self.coneAtTwoActors(
            wall: FakeProjectileWorld.Wall(x: 450, reference: FormID(0))
        )
        #expect(Set(world.damage.keys) == [Self.near, Self.far])
    }
}
