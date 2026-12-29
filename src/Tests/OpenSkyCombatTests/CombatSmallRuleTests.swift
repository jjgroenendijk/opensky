// Single rules of the fighters: scores, ranges, goals, and walks.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct CombatSmallRuleTests {
    @Test func theShareOfMagickaIsZeroWithoutAny() {
        var facts = CombatMagicFacts()
        #expect(facts.magickaShare == 0)
        facts.magicka = 25
        facts.magickaMaximum = 100
        #expect(facts.magickaShare == 0.25)
    }

    @Test func aLargeBlastKeepsAnAimedSpellFurtherAway() {
        let small = CombatMagicRange.aimed(reach: 3000, blastRadius: 0)
        let large = CombatMagicRange.aimed(reach: 3000, blastRadius: 600)
        #expect(large.minimum > small.minimum)
        #expect(small.maximum <= 3000)
    }

    @Test func anArcReachesByItsSpeedAndAStraightShotByItsRange() {
        let straight = ProjectileProfile(
            speed: 1000, gravityFactor: 0, range: 5000, collisionRadius: 2
        )
        let arc = ProjectileProfile(
            speed: 1000, gravityFactor: 1, range: 5000, collisionRadius: 2
        )
        #expect(CombatMagicItemReads.reach(of: straight) == 5000)
        #expect(CombatMagicItemReads.reach(of: arc) == NPCArcheryRange.ballisticRange(
            speed: 1000, gravity: arc.aimGravity
        ))
    }

    @Test func theGraphGivesTheHeadingInDegrees() {
        var aim = CombatShoutAim()
        aim.setHeadingMaximum(degrees: 90)
        #expect(aim.headingMaximum == .pi / 2)
    }

    /// Without a cost for it, the ground round the target is closed.
    @Test func theWalkToASpotKeepsAwayFromTheTarget() {
        var search = CombatSpotSearch(
            leastDistance: 200, target: SIMD3(1, 2, 3), searchLimit: 900
        )
        let closed = search.walk(to: SIMD3(500, 0, 0), pace: .run)
        #expect(closed.goal == SIMD3(500, 0, 0))
        #expect(closed.pace == .run)
        #expect(closed.searchLimit == 900)
        #expect(closed.avoids.map(\.isClosed) == [true])
        #expect(closed.avoids.first?.radius == 200)
        search.zoneCost = 10
        let costly = search.walk(to: .zero)
        #expect(costly.avoids.map(\.isClosed) == [false])
        #expect(costly.avoids.first?.cost == 10)
    }

    @Test func aSearcherWalksToTheGoalOfItsTask() {
        let point = SIMD3<Float>(1, 0, 0)
        let door = CombatSearchDoor(
            key: .generated(9), place: .zero, standing: SIMD3(2, 0, 0)
        )
        let tile = NavigationSearchTile(
            id: NavigationTriangleID(navmesh: FormID(1), triangle: 0), centre: SIMD3(3, 0, 0),
            openEdges: 1
        )
        var look = CombatSearchDoorLook(door: door)
        func goal(_ task: CombatSearcher.Task) -> SIMD3<Float>? {
            CombatSearcher(task: task, newestPoint: 0).goal
        }
        #expect(goal(.stand(seconds: 1)) == nil)
        #expect(goal(.turn(toPoint: point)) == nil)
        #expect(goal(.walk(toPoint: point, untilTest: 1)) == point)
        #expect(goal(.look(at: tile, untilTest: 1)) == tile.centre)
        #expect(goal(.stroll(to: point)) == point)
        #expect(goal(.door(look)) == door.standing)
        look.isAtDoor = true
        #expect(goal(.door(look)) == nil)
    }

    @Test func aMissileOfASpellHangsWhereItHit() throws {
        let world = FakeProjectileWorld()
        let runtime = ProjectileRuntime(settings: .synthetic, world: world)
        func fire(_ profile: ProjectileProfile) throws -> Bool {
            runtime.fire(.spell(profile: profile, payload: CombatShotFixture.payload))
            let last = runtime.live.last
            let shot = try #require(last)
            return ProjectileLandings(owner: runtime).stick(shot, at: ProjectileImpact(
                distance: 0, position: SIMD3(100, 0, 0), target: nil, reference: FormID(0x20)
            ))
        }
        let plain = ProjectileProfile(
            speed: 1000, gravityFactor: 0, range: 4000, collisionRadius: 2
        )
        #expect(try !fire(plain), "nothing to show")
        #expect(try fire(plain.showing("Magic\\spike.nif")))
        #expect(runtime.hung.map(\.model) == ["Magic\\spike.nif"])
        #expect(runtime.hung.first?.actor == nil)
    }
}
