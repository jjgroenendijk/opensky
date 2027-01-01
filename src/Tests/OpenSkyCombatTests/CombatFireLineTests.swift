// The path of an NPC's shot and what blocks it
// (docs/skyrim/combat/npc-aim.md#the-line-of-fire).

import OpenSkyActorsInterface
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyMagicInterface
@testable import OpenSkyPhysics
import simd
import Testing

@MainActor
struct CombatFireLineTests {
    private static let foe = ReferenceKey.generated(7)
    private static let ally = ReferenceKey.generated(8)
    private static let spell = ReferenceKey.generated(9)
    private static let target = MeleeTarget(key: .player, feet: SIMD3(1000, 0, 0))

    private static func path(
        height: Float = 60, gravity: Float = 0, blast: Float = 0
    ) -> FirePath {
        FirePath(
            from: SIMD3(0, 0, height), to: SIMD3(1000, 0, height), speed: 1000,
            gravity: gravity, radius: 0, blastRadius: blast,
            blastCentre: SIMD3(1000, 0, height)
        )
    }

    /// A wall across the way at `x`, up to `top`. It answers a sweep that crosses it.
    private static func wall(
        at place: Float, top: Float = 10000
    ) -> (ShapeSweepQuery) -> ShapeSweepHit? {
        { query in
            let from = query.first
            let to = from + query.normalizedDirection * query.maximumDistance
            guard from.x < place, to.x >= place, from.z < top else { return nil }
            let travel = (place - from.x) / query.normalizedDirection.x
            return ShapeSweepHit(
                reference: FormID(1), distance: travel,
                position: from + query.normalizedDirection * travel, normal: SIMD3(-1, 0, 0),
                startsOverlapping: false
            )
        }
    }

    @Test func aPathWithoutGravityIsOneStraightLine() {
        #expect(Self.path().points == [SIMD3(0, 0, 60), SIMD3(1000, 0, 60)])
        let up = FirePath(
            from: .zero, to: SIMD3(0, 0, 100), speed: 10, gravity: 1, radius: 0, blastRadius: 0,
            blastCentre: SIMD3(0, 0, 100)
        )
        #expect(up.points.count == 2)
    }

    @Test func anArcHasFourPiecesAndEndsAtTheAimPoint() {
        let points = Self.path(gravity: 600).points
        #expect(points.count == 5)
        #expect(points.map(\.x) == [0, 250, 500, 750, 1000])
        #expect(abs(points[4].z - 60) < 0.5)
        // Half way the arc stands highest: gravity times the flight time squared over 8.
        #expect(points[2].z > 130)
        #expect(abs(points[1].z - points[3].z) < 0.5)
    }

    @Test func theFirstActorInTheWayDecides() {
        let path = Self.path()
        let between = MeleeTarget(key: Self.ally, feet: SIMD3(500, 0, 0))
        let clear = { (actors: [MeleeTarget], foes: Set<ReferenceKey>) in
            path.isClear(to: Self.target, actors: actors, foes: foes, sweep: { _ in nil })
        }
        #expect(clear([], []))
        #expect(clear([Self.target], []))
        #expect(!clear([between, Self.target], []))
        #expect(clear([between, Self.target], [Self.ally]))
    }

    @Test func aWallBlocksUnlessTheBlastReachesPastIt() {
        let clear = { (path: FirePath, wall: @escaping (ShapeSweepQuery) -> ShapeSweepHit?) in
            path.isClear(to: Self.target, actors: [Self.target], foes: [], sweep: wall)
        }
        #expect(!clear(Self.path(), Self.wall(at: 900)))
        // The ray from the wall to the middle of the target meets the same wall.
        #expect(!clear(Self.path(blast: 200), Self.wall(at: 900)))
        // A low wall: the shot at the feet meets it, and the ray passes over it.
        let low = Self.path(height: 20, blast: 200)
        let hitOnce = { (query: ShapeSweepQuery) in
            query.normalizedDirection.z > 0 ? nil : Self.wall(at: 900, top: 30)(query)
        }
        #expect(clear(low, hitOnce))
        #expect(!clear(Self.path(height: 20, blast: 50), hitOnce), "too far from the aim point")
        #expect(!clear(Self.path(height: 20), hitOnce))
    }

    /// A long piece is asked about in parts, so that a thin wall cannot lie between samples.
    @Test func aLongPieceIsSweptInShortParts() {
        var lengths: [Float] = []
        _ = Self.path().isClear(to: Self.target, actors: [], foes: []) {
            lengths.append($0.maximumDistance)
            return nil
        }
        #expect(lengths.allSatisfy { $0 <= 2 * Float(ShapeSweeper.sampleCount) + 0.01 })
        #expect(abs(lengths.reduce(0, +) - 1000) < 0.1)
    }

    /// The fake world's player stands at the origin, so these shots pass beside it.
    private static let wolf = ReferenceKey.generated(10)
    private static let wolfTarget = MeleeTarget(key: wolf, feet: SIMD3(1000, 500, 0))

    /// The loaded world: a spell's blast aims low, and at the normal point once it was blocked.
    @Test func theWorldTestsTheLineToTheChosenPoint() throws {
        let world = FakeCoordinatorWorld()
        let coordinator = CombatCoordinator(
            world: world, data: CombatSessionData(combat: .synthetic, archery: .synthetic)
        )
        let part = coordinator.loopWorld
        world.aimPoints[Self.wolf] = SIMD3(1000, 500, 90)
        world.actors = [
            CombatActorObservation(key: Self.foe, feet: SIMD3(0, 500, 0)),
            CombatActorObservation(key: Self.ally, feet: SIMD3(500, 500, 0), isDead: true)
        ]
        var line = CombatFireLine(
            shooter: CombatActorObservation(key: Self.foe, feet: SIMD3(0, 500, 0)),
            target: Self.wolfTarget,
            weapon: .spell(Self.spell)
        )
        #expect(part.combatLineIsClear(line), "a spell that launches nothing has no path")
        #expect(world.calls.surfaceQueries.isEmpty)
        #expect(part.combatMagic.launchPoint(of: line) == line.shooter.feet)

        world.calls.spellLaunches[Self.spell] = SpellLaunch(
            origin: SIMD3(0, 500, 90),
            profile: ProjectileProfile(speed: 1000, gravityFactor: 0), blastRadius: 330
        )
        #expect(part.combatMagic.launchPoint(of: line) == SIMD3(0, 500, 90))
        #expect(part.combatLineIsClear(line))
        #expect(try #require(world.calls.surfaceQueries.first).direction.z < 0)

        world.calls.surfaceQueries = []
        line.aimsNormally = true
        #expect(part.combatLineIsClear(line))
        #expect(world.calls.surfaceQueries.allSatisfy { $0.direction.z == 0 })

        // A living ally in the way blocks.
        world.actors[1] = CombatActorObservation(key: Self.ally, feet: SIMD3(500, 500, 0))
        #expect(!part.combatLineIsClear(line))
        line.foes = [Self.ally]
        #expect(part.combatLineIsClear(line))

        // The player's body counts too.
        line.foes = []
        world.actors = []
        let through = MeleeTarget(key: Self.wolf, feet: SIMD3(0, -500, 0))
        world.aimPoints[Self.wolf] = SIMD3(0, -500, 90)
        #expect(!part.combatLineIsClear(CombatFireLine(
            shooter: line.shooter, target: through, weapon: line.weapon
        )))
    }

    /// An archer without an arrow has nothing to test, and one with an arrow has a path.
    @Test func anArrowIsTestedFromItsBow() throws {
        let world = FakeCoordinatorWorld()
        let coordinator = try CombatCoordinator(
            world: world,
            data: CombatSessionData(
                combat: .synthetic, archery: .synthetic,
                items: CombatNPCArcherShotTests.archerItems()
            )
        )
        let part = coordinator.loopWorld
        let line = CombatFireLine(
            shooter: CombatActorObservation(key: Self.foe, feet: SIMD3(0, 500, 0)),
            target: Self.wolfTarget,
            weapon: .bow(MeleeWeaponProfile(
                damage: 7, reach: 1, handType: .bow
            ))
        )
        world.calls.surfaceHit = ShapeSweepHit(
            reference: FormID(1), distance: 10, position: SIMD3(10, 500, 96),
            normal: SIMD3(-1, 0, 0), startsOverlapping: false
        )
        #expect(part.combatLineIsClear(line))
        world.equipped[Self.foe] = [(item: FormID(0x810), temperLevel: 0)]
        #expect(!part.combatLineIsClear(line))
    }
}
