// The heading controller and the velocity step every mover uses
// (docs/formats/movement-types.md#acceleration).

import OpenSkyWorldInterface
import simd
import Testing

struct MovementRampTests {
    @Test func theAngleControllerSpeedsUpBrakesAndStopsOnTheTarget() {
        var controller = AngleController()
        var heading: Float = 0
        let target: Float = 1
        var steps = 0
        while abs(target - heading) > 0.0001 || controller.rate != 0, steps < 400 {
            heading += controller.step(
                error: target - heading, maximumRate: 3, acceleration: 12, deltaTime: 1 / 60
            )
            #expect(heading <= target + 0.0001)
            steps += 1
        }
        #expect(abs(heading - target) < 0.02)
        #expect(steps < 120)
    }

    @Test func theRateChangesByAtMostTheAccelerationEachFrame() {
        var controller = AngleController()
        let turn = controller.step(error: 2, maximumRate: 5, acceleration: 4, deltaTime: 0.1)
        #expect(abs(controller.rate - 0.4) < 1e-5)
        #expect(abs(turn - 0.04) < 1e-5)
        #expect(controller.step(error: 2, maximumRate: 5, acceleration: 4, deltaTime: 0) == 0)
    }

    @Test func theDeadZoneStopsASmallTurn() {
        var controller = AngleController()
        #expect(controller.step(error: 0.01, maximumRate: 5, acceleration: 4, deltaTime: 0.1) == 0)
        #expect(controller.rate == 0)
    }

    @Test func theAccelerationIsTheTurnRateOverTheRaceTime() {
        let acceleration = AngleController.acceleration(rate: 0, turnRate: 4.712389, time: 0.25)
        #expect(abs(acceleration - 4.712389 / 0.25) < 1e-4)
        #expect(AngleController.acceleration(rate: 6, turnRate: 3, time: 0) == 6)
    }

    @Test func aStraightRampMovesTheSpeedByTheRates() {
        let limits = VelocityRamp.Limits(acceleration: 100, deceleration: 400, turnRate: 1)
        let faster = VelocityRamp.step(
            velocity: SIMD2(100, 0), wanted: SIMD2(400, 0), limits: limits, deltaTime: 0.5
        )
        #expect(simd_distance(faster, SIMD2(150, 0)) < 0.5)
        let slower = VelocityRamp.step(
            velocity: SIMD2(300, 0), wanted: .zero, limits: limits, deltaTime: 0.5
        )
        #expect(simd_distance(slower, SIMD2(100, 0)) < 0.5)
        let start = VelocityRamp.step(
            velocity: .zero, wanted: SIMD2(0, 400), limits: limits, deltaTime: 0.5
        )
        #expect(simd_distance(start, SIMD2(0, 50)) < 0.5)
    }

    @Test func aReversalSlowsToAStopFirst() {
        let limits = VelocityRamp.Limits(acceleration: 100, deceleration: 400, turnRate: 1)
        let next = VelocityRamp.step(
            velocity: SIMD2(100, 0), wanted: SIMD2(-100, 0), limits: limits, deltaTime: 0.1
        )
        #expect(next.x > 59 && next.x < 61)
        #expect(abs(next.y) < 0.001)
    }

    @Test func theRaceTimesBecomeRates() {
        let limits = VelocityRamp.Limits.race(
            accelerationTime: 1, decelerationTime: 0, reference: 450, turnRate: 2
        )
        #expect(limits == VelocityRamp.Limits(acceleration: 450, deceleration: 450, turnRate: 2))
    }
}

struct GroundTiltTests {
    @Test func theTargetTakesTheNormalInTheActorsFrame() {
        let normal = simd_normalize(SIMD3<Float>(-0.2, 0, 1))
        // Facing +Y, the actor's right is +X, so the roll is minus the right part.
        let target = GroundTilt.target(
            normal: normal, yaw: .pi / 2, frontBack: true, leftRight: true
        )
        #expect(abs(target.roll - 0.196) < 0.001)
        #expect(abs(target.pitch) < 1e-5)
        let only = GroundTilt.target(
            normal: normal, yaw: .pi / 2, frontBack: true, leftRight: false
        )
        #expect(only.roll == 0)
    }

    @Test func aSteepGroundIsClampedAndApproachedByThirtyPercent() {
        let target = GroundTilt.target(
            normal: SIMD3(0, 1, 0.1), yaw: .pi / 2, frontBack: true, leftRight: true
        )
        #expect(target.pitch == GroundTilt.limit)
        var tilt = GroundTilt()
        tilt.approach(GroundTilt(pitch: 1, roll: -1))
        #expect(abs(tilt.pitch - 0.3) < 1e-6)
        #expect(abs(tilt.roll + 0.3) < 1e-6)
    }
}
