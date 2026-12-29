// The arrows that hang on an actor: how many, how long, and how they go.
// See docs/skyrim/combat/projectiles.md#an-arrow-in-an-actor.

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyPhysics
import simd
import Testing

@MainActor
struct ProjectileHungArrowTests {
    private static let actor = ReferenceKey.generated(7)

    private static func world() -> FakeProjectileWorld {
        let world = FakeProjectileWorld()
        world.arrowCount = 20
        world.targets = [MeleeTarget(key: actor, feet: SIMD3(500, 0, -64))]
        world.bodyStrike = ActorBodyStrike(
            position: SIMD3(490, 0, 0), normal: SIMD3(-1, 0, 0),
            node: StruckNode(
                name: "Spine", toWorld: MatrixMath.translation(SIMD3(500, 0, 0))
            )
        )
        return world
    }

    private static func hit(_ runtime: ProjectileRuntime, by profile: ProjectileProfile? = nil) {
        runtime.fire(.arrow(
            profile: profile ?? ProjectileProfile(
                speed: 1000, gravityFactor: 0, range: 4000, collisionRadius: 2
            ).showing("Weapons\\arrow.nif"),
            damage: ArcheryDamage.resolve(bowDamage: 15, arrowDamage: 0),
            weapon: FormID(0x0001_397E), ammunition: FormID(0x0001_397D)
        ))
        while !runtime.live.isEmpty {
            runtime.advance(by: 1.0 / 60)
        }
    }

    private static func advance(_ runtime: ProjectileRuntime, seconds: Float) {
        for _ in 0 ..< Int(seconds * 60) {
            runtime.advance(by: 1.0 / 60)
        }
    }

    private static func runtime(_ world: FakeProjectileWorld) -> ProjectileRuntime {
        ProjectileRuntime(settings: .synthetic, world: world)
    }

    @Test func anArrowHangsOnTheStruckNodeAndMovesWithIt() throws {
        let world = Self.world()
        let runtime = Self.runtime(world)
        Self.hit(runtime)

        #expect(world.spawned.isEmpty, "only a picture")
        let hung = try #require(runtime.hung.first)
        #expect(hung.actor == Self.actor)
        #expect(hung.transform(nodes: [:]) == nil)
        // The contact is 10 units before the node, and the arrow sits 20 units deep.
        let moved = try #require(hung.transform(
            nodes: ["Spine": MatrixMath.translation(SIMD3(0, 0, 100))]
        ))
        #expect(abs(moved.columns.3.x - 10) < 0.05)
        #expect(abs(moved.columns.3.z - 100) < 1)
        #expect(runtime.readout.hung.map(\.node) == ["Spine"])
    }

    @Test func aFourthArrowRemovesTheOldestAtOnce() {
        let world = Self.world()
        let runtime = Self.runtime(world)
        for _ in 0 ..< 4 {
            Self.hit(runtime)
        }
        #expect(runtime.hung.map(\.id) == [2, 3, 4])
        #expect(world.damage[Self.actor] != nil)
    }

    /// Ten seconds, then a fade of two, and a look about once a second.
    @Test func anArrowFadesOutAfterItsTime() throws {
        let world = Self.world()
        let runtime = Self.runtime(world)
        Self.hit(runtime)

        Self.advance(runtime, seconds: 9)
        #expect(try #require(runtime.hung.first).fade == nil)
        Self.advance(runtime, seconds: 3)
        let fade = try #require(runtime.hung.first?.fade)
        #expect(fade > 0)
        Self.advance(runtime, seconds: 3)
        #expect(runtime.hung.isEmpty)
        #expect(world.spawned.isEmpty)
    }

    @Test func oneUpdateTakesOffATenthOfTheFadeAtMost() {
        var hung = HungProjectile(id: 1, place: .world(
            matrix_identity_float4x4, in: .exterior(CellCoordinate(x: 0, y: 0))
        ), model: "a.nif")
        hung.advanceFade(by: 1)
        #expect(hung.fade == nil)
        hung.startFade()
        hung.advanceFade(by: 0.1)
        #expect(hung.fade == 0.05)
        hung.advanceFade(by: 1)
        #expect(hung.fade.map { abs($0 - 0.15) < 1e-6 } == true)
    }

    @Test func aDeadActorKeepsItsArrows() {
        let world = Self.world()
        world.host = .still
        let runtime = Self.runtime(world)
        Self.hit(runtime)
        Self.advance(runtime, seconds: 20)
        #expect(runtime.hung.count == 1)

        world.host = .gone
        Self.advance(runtime, seconds: 2)
        #expect(runtime.hung.isEmpty)
    }

    @Test func nothingHangsOnAChild() {
        let world = Self.world()
        world.host = .holdsNone
        let runtime = Self.runtime(world)
        Self.hit(runtime)
        #expect(runtime.hung.isEmpty)
    }

    @Test func aScriptPullsOutTheArrowsOfOneActor() {
        let world = Self.world()
        let runtime = Self.runtime(world)
        Self.hit(runtime)
        #expect(runtime.removeArrows(hungOn: .generated(8)) == 0)
        #expect(runtime.removeArrows(hungOn: Self.actor) == 1)
        #expect(runtime.hung.isEmpty)
        #expect(world.spawned.isEmpty)
    }
}
