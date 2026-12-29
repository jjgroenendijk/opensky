// MagicHoldCore: the Telekinesis pull, the spring of a magic hold, and the Guide trail.

@testable import OpenSkyFormatsESM
@testable import OpenSkyMagic
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd
import Testing

struct MagicHoldCoreTests {
    /// 50 units a second at first, 400 more each second, until the least distance. The speed
    /// grows before the object moves.
    @Test func telekinesisPullsFasterThenCharges() {
        var pull = TelekinesisPull(objectDistance: 1000, least: 64)
        #expect(pull.pointDistance == 1030)
        pull.advance(by: 1)
        #expect(pull.distance == 550)
        #expect(pull.speed == 450)
        pull.advance(by: 1)
        #expect(pull.isComplete)
        #expect(pull.pointDistance == 94)
        #expect(pull.throwSpeed(isDual: false) == 1000)
        pull.advance(by: 2)
        #expect(pull.throwSpeed(isDual: false) == 1020)
        pull.advance(by: 9)
        #expect(pull.throwSpeed(isDual: true) == 2060)
    }

    @Test func theTopSpeedAndTheLeastDistanceHold() {
        var pull = TelekinesisPull(objectDistance: 2000, least: 64)
        pull.advance(by: 3)
        #expect(pull.speed == 1000)
        #expect(pull.distance == 64)
    }

    /// An object nearer than the least distance is pushed out to it by the first step.
    @Test func aNearObjectIsCompleteAfterOneStep() {
        var pull = TelekinesisPull(objectDistance: 20, least: 64)
        #expect(!pull.isComplete)
        #expect(pull.distance == 20)
        pull.advance(by: 0.01)
        #expect(pull.isComplete)
        #expect(pull.distance == 64)
        #expect(pull.charge == 0)
    }

    /// The object does not move out again once the wall is gone.
    @Test func aWallShortensThePullForGood() {
        var pull = TelekinesisPull(objectDistance: 500, least: 64)
        pull.shorten(to: 100)
        pull.shorten(to: 300)
        #expect(pull.distance == 100)
        pull.shorten(to: -5)
        #expect(pull.distance == 0)
    }

    /// Only a heavy contact more than 10 units off breaks a magic hold.
    @Test func aMagicHoldNeverBreaksByDistance() {
        let spring = MagicHoldSpring.object
        let far = SIMD3<Float>(5000, 0, 0)
        #expect(!spring.letsGo(target: far, held: .zero, objectMass: 1, heaviestContact: 4))
        #expect(spring.letsGo(target: far, held: .zero, objectMass: 1, heaviestContact: 5))
    }

    /// From rest, one step takes the elasticity share of the gap: 0.075 of 10 units in 0.1 s
    /// is 7.5 units a second, times 1 - 0.95 x 0.1.
    @Test func theSpringTakesItsShareOfTheGap() {
        let velocity = MagicHoldSpring.object.velocity(
            position: .zero, velocity: .zero, target: SIMD3(10, 0, 0), dt: 0.1
        )
        #expect(abs(velocity.x - 6.7875) < 0.001)
    }

    @Test func aTrailStopsAtItsWaypointLimit() {
        let path: [SIMD3<Float>] = [.zero, SIMD3(100, 0, 0), SIMD3(100, 100, 0)]
        let trail = MagicHoldCore.trail(along: path, spacing: 40, limit: 4)
        let expected: [SIMD3<Float>] = [
            SIMD3(40, 0, 0), SIMD3(80, 0, 0), SIMD3(100, 20, 0), SIMD3(100, 60, 0)
        ]
        #expect(trail.count == expected.count)
        #expect(zip(trail, expected).allSatisfy { simd_distance($0.position, $1) < 0.001 })
        #expect(trail.map(\.direction)
            == [SIMD3(1, 0, 0), SIMD3(1, 0, 0), SIMD3(0, 1, 0), SIMD3(0, 1, 0)])
        #expect(MagicHoldCore.trail(along: path, spacing: 40, limit: 0).isEmpty)
    }

    @Test func telekinesisReachIsTheBaseTimesTheMult() {
        var settings = MagicHoldSettings.vanilla
        settings.telekinesisDistanceMult = 1.5
        #expect(settings.telekinesisReach == 3150)
    }
}
