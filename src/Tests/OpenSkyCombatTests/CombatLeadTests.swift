// Where a fighter aims at a moving target, and where a shooter outside a fight does
// (docs/skyrim/combat/npc-aim.md#the-aim).

@testable import OpenSkyCombat
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

struct CombatLeadTests {
    private static let east = SIMD3<Float>(1, 0, 0)

    private static func lead(
        at distance: Float, releaseSeconds: Float = 0, velocity: SIMD3<Float> = SIMD3(0, 100, 0)
    ) -> SIMD3<Float> {
        NPCArcheryAim.combatLead(
            from: .zero, to: east * distance,
            shot: NPCArcheryAim.Shot(speed: 3600, releaseSeconds: releaseSeconds)
        ) { velocity * $0 }
    }

    /// At 3600 units a second, 180 units take the 0.05 s below which nothing is led.
    @Test func aCloseTargetIsNotLed() {
        #expect(Self.lead(at: 170).y == 0)
        #expect(Self.lead(at: 190).y > 5)
        #expect(Self.lead(at: 50, releaseSeconds: 0.033).y == 0)
        #expect(Self.lead(at: 70, releaseSeconds: 0.033).y > 5)
        #expect(Self.lead(at: 1, releaseSeconds: 0.167).y > 16)
    }

    @Test func theReleaseCountsInTheLead() {
        #expect(abs(Self.lead(at: 3600).y - 100) < 1)
        #expect(abs(Self.lead(at: 3600, releaseSeconds: 0.5).y - 150) < 1)
        #expect(Self.lead(at: 20000).y > 500, "a fight has no longest distance")
    }

    /// The target outruns the shot, so each round is later than the one before.
    @Test func aTargetThatOutrunsTheShotIsLedTenTimes() {
        var asked = 0
        _ = NPCArcheryAim.combatLead(
            from: .zero, to: Self.east * 1000, shot: NPCArcheryAim.Shot(speed: 1000)
        ) {
            asked += 1
            return SIMD3(2000, 0, 0) * $0
        }
        #expect(asked == NPCArcheryAim.leadIterations)
    }

    @Test func aBeamIsNotLed() {
        let aim = NPCArcheryAim.combatLead(
            from: .zero, to: Self.east * 1000, shot: NPCArcheryAim.Shot(speed: .infinity)
        ) { _ in .one }
        #expect(aim == Self.east * 1000)
    }

    // MARK: - Outside a fight

    private static func plain(
        to point: SIMD3<Float>, velocity: SIMD3<Float>, speed: Float = 2000, gravity: Float = 0
    ) -> SIMD3<Float> {
        NPCArcheryAim.plainLead(
            from: .zero, to: point, velocity: velocity, speed: speed, gravity: gravity
        )
    }

    @Test func aPlainLeadHasLimits() {
        let side = SIMD3<Float>(0, 100, 0)
        #expect(Self.plain(to: Self.east * 1000, velocity: .zero) == Self.east * 1000)
        #expect(abs(Self.plain(to: Self.east * 1000, velocity: side).y - 50) < 2)
        #expect(Self.plain(to: Self.east * 50, velocity: side).y > 2, "no least flight time")
        #expect(Self.plain(to: Self.east * 9000, velocity: side) == Self.east * 9000)
        #expect(Self.plain(to: Self.east * 0.5, velocity: side) == Self.east * 0.5)
    }

    /// A target that runs away keeps its last point within the limit.
    @Test func aPlainLeadStopsAtTheLimitOnTheWay() {
        let aim = Self.plain(to: Self.east * 8000, velocity: Self.east * 1900)
        #expect(aim.x > 8192)
        #expect(abs(aim.x - (8000 + 1900 * 4)) < 1)
    }

    /// A shot at 45 degrees covers the ground at cos 45 of its speed, and its line starts up.
    @Test func gravityMakesAPlainLeadLongerAndHigher() {
        let aim = Self.plain(
            to: Self.east * 1000, velocity: SIMD3(0, 0.1, 0), speed: 1000, gravity: 1000
        )
        #expect(abs(aim.y - 0.1 * Float(2).squareRoot()) < 0.005)
        #expect(abs(aim.z - 1000) < 1)
        let far = Self.plain(
            to: SIMD3(9000, 0, 500), velocity: .zero, speed: 1000, gravity: 1000
        )
        #expect(far == SIMD3(9000, 0, 0), "a first round out of reach gives a level shot")
    }

    // MARK: - The movement of the target

    @Sendable private static func noMesh(_: SIMD3<Float>, _: SIMD3<Float>) -> SIMD3<Float>? {
        nil
    }

    @Test func aTargetOnAPathFollowsItToItsEnd() {
        let motion = TargetMotion(
            velocity: SIMD3(0, -50, 0),
            route: .walk([SIMD3(100, 0, 0), SIMD3(100, 100, 0)]), routeSpeed: 100
        )
        func place(_ seconds: Float) -> SIMD3<Float> {
            motion.place(from: .zero, after: seconds, held: Self.noMesh)
        }
        #expect(place(0.5) == SIMD3(50, 0, 0))
        #expect(place(1.5) == SIMD3(100, 50, 0))
        #expect(place(9) == SIMD3(100, 100, 0))
        #expect(motion.pathYaw(from: .zero, after: 0.5) == 0)
        #expect(motion.pathYaw(from: .zero, after: 1.5) == atan2(Float(1), 0))
        #expect(TargetMotion().pathYaw(from: .zero, after: 1) == nil)
    }

    /// Only a way over 32 units is looked up on the navmesh.
    @Test func aLongStraightWayIsHeldOnTheNavmesh() {
        let motion = TargetMotion(velocity: SIMD3(100, 0, 0))
        let held = SIMD3<Float>(40, 0, 7)
        #expect(motion.place(from: .zero, after: 0.25) { _, _ in held } == SIMD3(25, 0, 0))
        #expect(motion.place(from: .zero, after: 1) { _, _ in held } == held)
        #expect(motion.place(from: .zero, after: 1, held: Self.noMesh) == SIMD3(100, 0, 0))
    }

    // MARK: - The speed of the player

    private static func mean(
        _ velocities: [(seconds: Float, velocity: SIMD3<Float>)]
    ) -> SIMD3<Float> {
        var mean = PlayerTravelMean()
        for part in velocities {
            for _ in 0 ..< Int((part.seconds / 0.05).rounded()) {
                mean.note(part.velocity, after: 0.05)
            }
        }
        return mean.velocity
    }

    @Test func thePlayersSpeedIsSmoothedOverASecond() {
        let run = SIMD3<Float>(370, 0, 0)
        #expect(simd_distance(Self.mean([(2, run)]), run) < 0.1)
        let started = Self.mean([(2, .zero), (0.5, run)])
        #expect(abs(started.x - 185) < 20)
        #expect(Self.mean([(2, run), (0.05, .zero)]) == .zero, "a stop counts at once")
    }

    /// Only a turn to the right is taken ahead.
    @Test func aTurnToTheRightIsTakenAhead() {
        func turning(_ degrees: Float) -> (now: SIMD3<Float>, mean: SIMD3<Float>) {
            var mean = PlayerTravelMean()
            var now = SIMD3<Float>.zero
            for step in 0 ..< 60 {
                let angle = degrees * .pi / 180 * 0.05 * Float(step)
                now = SIMD3(cos(angle), sin(angle), 0.1) * 370
                mean.note(now, after: 0.05)
            }
            return (now, mean.velocity)
        }
        func heading(_ way: SIMD3<Float>) -> Float {
            atan2(way.y, way.x) * 180 / .pi
        }
        let right = turning(-60)
        #expect(abs(remainder(heading(right.mean) - heading(right.now), 360) + 30) < 1)
        #expect(right.mean.z == 0)
        #expect(abs(simd_length(right.mean) - 306) < 15)
        let left = turning(60)
        #expect(abs(remainder(heading(left.mean) - heading(left.now), 360)) < 1)
        #expect(left.mean.z > 0)
    }
}
