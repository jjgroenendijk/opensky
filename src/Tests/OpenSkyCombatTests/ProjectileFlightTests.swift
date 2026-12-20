// The flight model: each step moves by the old velocity, then gravity changes the
// velocity. Gravity is the flight's own 686.38 units/s^2 times the PROJ factor.

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct ProjectileFlightTests {
    private let profile = ProjectileProfile(speed: 1000, gravityFactor: 1, range: 5000)

    @Test func launchPointsTheVelocityAlongTheAimRayAtTheRecordsSpeed() {
        let state = ProjectileFlight.launch(
            from: SIMD3(10, 20, 30), along: SIMD3(2, 0, 0), profile: profile
        )

        #expect(state.position == SIMD3(10, 20, 30))
        #expect(state.velocity == SIMD3(1000, 0, 0))
        #expect(state.travelled == 0)
        #expect(state.age == 0)
    }

    @Test func aPartialDrawLaunchesSlower() {
        let state = ProjectileFlight.launch(
            from: SIMD3(), along: SIMD3(1, 0, 0), profile: profile, speedScale: 0.35
        )

        #expect(abs(state.velocity.x - 350) < 0.001)
    }

    @Test func flightGravityIsItsOwnConstant() {
        #expect(abs(ProjectileFlight.gravity - 686.3787) < 0.001)
        #expect(ProjectileFlight.gravity < PhysicsStep.gravity)
    }

    @Test func aStepMovesBeforeGravityChangesTheVelocity() {
        let start = ProjectileFlight.launch(
            from: SIMD3(), along: SIMD3(1, 0, 0), profile: profile
        )

        let stepped = ProjectileFlight.step(start, profile: profile, dt: 0.5)

        #expect(abs(stepped.position.x - 500) < 0.001)
        #expect(stepped.position.z == 0)
        #expect(abs(stepped.velocity.z + ProjectileFlight.gravity * 0.5) < 0.001)
        #expect(abs(stepped.age - 0.5) < 0.0001)
        #expect(abs(stepped.travelled - 500) < 0.001)

        let second = ProjectileFlight.step(stepped, profile: profile, dt: 0.5)
        #expect(abs(second.position.z + ProjectileFlight.gravity * 0.25) < 0.001)
    }

    /// Fired 45 degrees up at 1000 units/s, the vertical speed is 707.1, so the
    /// continuous arc tops out at v^2 / 2g = 364.2 units and lands after 2.06 s.
    @Test func aBallisticArcFollowsTheClosedFormWithinOneStep() {
        let launch = ProjectileFlight.launch(
            from: SIMD3(), along: SIMD3(1, 0, 1), profile: profile
        )
        let apex = ProjectileFlight.apexHeight(of: launch, profile: profile)
        #expect(abs(apex - 364.23) < 0.01)

        var state = launch
        var highest: Float = 0
        var steps = 0
        while state.position.z >= 0, steps < 1000 {
            state = ProjectileFlight.step(
                state, profile: profile, dt: PhysicsStep.fixedTimeStep
            )
            highest = max(highest, state.position.z)
            steps += 1
        }
        let oneStep = 707.2 * PhysicsStep.fixedTimeStep
        #expect(abs(highest - apex) < oneStep)
        #expect(abs(state.age - 2.0604) < 2 * PhysicsStep.fixedTimeStep)
    }

    /// An iron arrow, gravity 0.35 at 3600 units/s, drops 9.27 units over 1000 units.
    @Test func anIronArrowDropsNineUnitsOverAThousand() {
        let arrow = ProjectileProfile(speed: 3600, gravityFactor: 0.35)
        let drop = ProjectileFlight.drop(
            of: arrow, atHorizontalDistance: 1000, launchDirection: SIMD3(1, 0, 0)
        )

        #expect(abs((drop ?? 0) - 9.27) < 0.01)
    }

    @Test func aLobberFliesAtFullGravityWhateverItsRecordSays() {
        var lobber = ProjectileProfile(speed: 1000, gravityFactor: 0)
        lobber.kind = .lobber

        #expect(ProjectileFlight.acceleration(of: lobber).z == -ProjectileFlight.gravity)
    }

    @Test func aStuckProjectilesPitchStopsShortOfVertical() {
        let down = ProjectileImpactQuery.stuckRotation(alongFlight: SIMD3(0, 0, -1))
        let up = ProjectileImpactQuery.stuckRotation(alongFlight: SIMD3(0, 0, 1))

        #expect(down.y == ProjectileFlight.largestPitch)
        #expect(up.y == -ProjectileFlight.largestPitch)
    }

    @Test func dropIsUnreportableWhenTheShotHasNoHorizontalSpeed() {
        let drop = ProjectileFlight.drop(
            of: profile, atHorizontalDistance: 1000, launchDirection: SIMD3(0, 0, 1)
        )

        #expect(drop == nil)
    }

    @Test func aProfileWithNoGravityFliesStraight() {
        let flat = ProjectileProfile(speed: 1000, gravityFactor: 0)
        let launch = ProjectileFlight.launch(
            from: SIMD3(), along: SIMD3(1, 0, 0), profile: flat
        )

        let stepped = ProjectileFlight.step(launch, profile: flat, dt: 2)

        #expect(stepped.position.z == 0)
        #expect(abs(stepped.position.x - 2000) < 0.001)
        #expect(ProjectileFlight.drop(of: flat, after: 10) == 0)
    }

    @Test func theAimRayIsTiltedUpByTheSettingsAngle() {
        let level = ProjectileFlight.aimDirection(
            cameraForward: SIMD3(1, 0, 0), tiltDegrees: 2.5
        )

        // A 2.5 degree tilt on a level ray puts sin(2.5 degrees) on z.
        #expect(abs(level.z - sinf(2.5 * Float.pi / 180)) < 0.0001)
        #expect(abs(simd_length(level) - 1) < 0.0001)
    }

    @Test func aZeroTiltLeavesTheAimRayAlone() {
        let direction = ProjectileFlight.aimDirection(
            cameraForward: SIMD3(0, 2, 0), tiltDegrees: 0
        )

        #expect(direction == SIMD3(0, 1, 0))
    }

    /// A ray aimed straight up has no horizontal axis to pitch about, and is
    /// left alone rather than producing a NaN heading.
    @Test func aVerticalAimRayIsNotTilted() {
        let direction = ProjectileFlight.aimDirection(
            cameraForward: SIMD3(0, 0, 1), tiltDegrees: 2.5
        )

        #expect(direction == SIMD3(0, 0, 1))
    }

    /// A record carrying a NaN must produce a projectile that goes nowhere,
    /// never one whose position becomes NaN and poisons every query it touches.
    @Test func nonFiniteRecordValuesAreNeutralized() {
        let broken = ProjectileProfile(
            speed: .nan, gravityFactor: -1, range: .infinity, lifetime: .nan
        )

        #expect(broken.speed == 0)
        #expect(broken.gravityFactor == 0)
        #expect(broken.range == 0)
        #expect(broken.lifetime == 0)
        #expect(broken.isFlyable == false)
    }

    @Test func aDegenerateAimDirectionStillProducesAUnitRay() {
        let direction = ProjectileFlight.normalized(SIMD3())

        #expect(direction == SIMD3(1, 0, 0))
    }
}
