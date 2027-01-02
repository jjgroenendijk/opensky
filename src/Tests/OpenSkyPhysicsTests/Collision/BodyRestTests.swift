// The rest rule of the game: the two pose checks, the islands, and the brake on slow bodies.
// See docs/skyrim/physics/rest.md.

import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
@testable import OpenSkyPhysics
import simd
import Testing

struct BodyRestTests {
    private static let step: Float = 1.0 / 120

    private static func cube(_ key: UInt64 = 1, x: Float = 0) -> DynamicBody {
        DynamicBodyScene.cube(key: .generated(key), center: SIMD3(x, 0, 10))
    }

    /// Seconds until the body counts as still while `move` places it at each step.
    private static func restTime(_ move: (inout DynamicBody, Float) -> Void) -> Float? {
        var body = cube()
        var rest = BodyRest()
        for index in 0 ..< 600 {
            let time = Float(index) * step
            move(&body, time)
            rest.advance(body, by: step)
            if rest.isStill {
                return time
            }
        }
        return nil
    }

    /// The first check stores the pose, so six passes take seven checks of 4/60 s.
    @Test func aStillBodyRestsInHalfASecond() throws {
        let time = try #require(Self.restTime { _, _ in })
        #expect(abs(time - 28.0 / 60) < 0.02)
    }

    /// A shake inside the limit rests at any speed; a wider one needs the slow check.
    @Test func theDistanceCountsAndNotTheSpeed() throws {
        func shake(_ width: Float) -> Float? {
            Self.restTime { body, time in
                body.position.x = Int(time / Self.step).isMultiple(of: 3) ? width : 0
            }
        }
        #expect(try #require(shake(1)) < 0.6)
        #expect(try #require(shake(4)) > 1.6)
        #expect(shake(8) == nil)
    }

    /// The stored pose stays while the checks pass, so a creep never rests.
    @Test func aSlowCreepAddsUp() {
        #expect(Self.restTime { body, time in body.position.x = 6 * time } == nil)
        #expect(Self.restTime { body, time in body.position.x = 2 * time } != nil)
    }

    @Test func aTurnKeepsABodyAwakeAndTheNegativeQuaternionIsNoTurn() {
        #expect(Self.restTime { body, time in
            body.orientation = simd_quatf(angle: time, axis: SIMD3(0, 0, 1))
        } == nil)
        #expect(Self.restTime { body, time in
            let sign: Float = Int(time / Self.step).isMultiple(of: 3) ? 1 : -1
            body.orientation = simd_quatf(vector: SIMD4(0, 0, 0, sign))
        } != nil)
    }

    /// One body that moves keeps every body tied to it awake, and no other.
    @Test func anIslandRestsAndWakesTogether() {
        var bodies = [Self.cube(1), Self.cube(2, x: 100), Self.cube(3, x: 200)]
        for index in 0 ..< 240 {
            bodies[0].position.x = Float(index)
            DynamicBodySolver.updateRest(&bodies, ties: [(0, 1)], dt: Self.step)
        }
        #expect(bodies.map(\.isSleeping) == [false, false, true])
        for _ in 0 ..< 240 {
            DynamicBodySolver.updateRest(&bodies, ties: [(0, 1)], dt: Self.step)
        }
        #expect(bodies.map(\.isSleeping) == [true, true, true])
        bodies[0].wake()
        DynamicBodySolver.updateRest(&bodies, ties: [(0, 1)], dt: Self.step)
        #expect(bodies.map(\.isSleeping) == [false, false, true])
    }

    @Test func aBodyThatMayNotRestStaysAwake() {
        let cube = Self.cube()
        var definition = cube.definition
        definition.mayRest = false
        var bodies = [DynamicBody(
            key: cube.key, reference: cube.reference, cell: cube.placingCell,
            definition: definition, originPosition: cube.position, orientation: cube.orientation
        )]
        for _ in 0 ..< 600 {
            DynamicBodySolver.updateRest(&bodies, ties: [], dt: Self.step)
        }
        #expect(!bodies[0].isSleeping)
    }

    /// 0.05 m/s keeps 0.968 to the fourth of its speed in one game step, however many
    /// iterations this solver makes in it.
    @Test(arguments: [4, 8, 32])
    func aSlowBodyLosesAnEighthOfItsSpeedInAStep(iterations: Int) {
        let metre = NIFCollisionModel.havokToEngineScale
        var bodies = [Self.cube()]
        bodies[0].linearVelocity.x = 0.05 * metre
        let brake = SlowBodyBrake(iterationTime: 1 / (60 * Float(iterations)))
        for _ in 0 ..< iterations {
            brake.apply(to: &bodies, jointed: [0])
        }
        #expect(abs(bodies[0].linearVelocity.x / metre - 0.05 * 0.878) < 0.0002)
    }

    @Test func theBrakeStopsAVerySlowBodyAndLeavesAFastOneAlone() {
        let metre = NIFCollisionModel.havokToEngineScale
        let brake = SlowBodyBrake(iterationTime: 1.0 / 240)
        var bodies = [Self.cube(1), Self.cube(2), Self.cube(3)]
        bodies[0].linearVelocity.x = 0.004 * metre
        bodies[1].linearVelocity.x = 0.11 * metre
        bodies[2].linearVelocity.x = 0.05 * metre
        bodies[2].angularVelocity.x = 0.06
        let before = bodies.map(\.linearVelocity.x)
        brake.apply(to: &bodies, jointed: [0, 1, 2])
        #expect(bodies[0].linearVelocity == .zero)
        #expect(bodies[1].linearVelocity.x == before[1])
        #expect(bodies[2].linearVelocity.x == before[2], "the spin counts too")
    }
}
