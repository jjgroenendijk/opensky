// A fast travel on a ridden dragon moves the point the dragon circles toward the marker,
// and ends 512 units short of it.

@testable import OpenSkyPlayer
import simd
import Testing

struct RiddenDragonTravelTests {
    private static let home = SIMD3<Float>(0, 0, 2000)

    private static func reads(player: SIMD3<Float>, queued: Int = 0) -> RiddenTravelReads {
        RiddenTravelReads(player: player, waitMarker: SIMD3(-5000, 0, 0), queuedLoads: queued)
    }

    /// The worked example: 10,000 units with nothing loading moves 1050 units a second
    /// and ends after about 9.0 s.
    @Test func theTripEndsAt512UnitsAfterAboutNineSeconds() {
        var travel = RiddenDragonTravel(
            destination: SIMD3(10000, 0, 0), home: Self.home,
            reads: Self.reads(player: Self.home)
        )
        #expect(travel.stage == .flying)
        #expect(travel.step(deltaTime: 0, reads: Self.reads(player: Self.home)) == .resetAI)
        var seconds: Float = 0
        var result = RiddenDragonTravel.StepResult.going
        while result == .going, seconds < 20 {
            let player = SIMD3(travel.point.x, 0, 2000)
            result = travel.step(deltaTime: 0.01, reads: Self.reads(player: player))
            seconds += 0.01
        }
        #expect(result == .arrived)
        #expect(abs(seconds - 9.04) < 0.02)
        #expect(travel.point == SIMD3(10000, 0, 0))
    }

    /// Away from the point, it first moves to the wait marker, 1000 above the player,
    /// and the flight starts once the player is within 700 units of it.
    @Test func aFarPlayerWaitsForThePointAtTheMarker() {
        let player = SIMD3<Float>(-4500, 0, 300)
        var travel = RiddenDragonTravel(
            destination: SIMD3(10000, 0, 0), home: Self.home, reads: Self.reads(player: player)
        )
        #expect(travel.stage == .waiting)
        #expect(travel.point == SIMD3(-5000, 0, 1300))
        #expect(travel.step(deltaTime: 0.1, reads: Self.reads(player: SIMD3(0, 0, 0))) == .resetAI)
        #expect(travel.step(deltaTime: 0.1, reads: Self.reads(player: SIMD3(0, 0, 0))) == .going)
        #expect(travel.step(deltaTime: 0.1, reads: Self.reads(player: player)) == .resetAI)
        #expect(travel.stage == .flying)
    }

    /// The point never leads the player by more than 6144 units.
    @Test func aPointTooFarAheadRecovers() {
        var travel = RiddenDragonTravel(
            destination: SIMD3(100_000, 0, 0), home: Self.home,
            reads: Self.reads(player: Self.home)
        )
        _ = travel.step(deltaTime: 0, reads: Self.reads(player: Self.home))
        var result = RiddenDragonTravel.StepResult.going
        for _ in 0 ..< 1000 where result == .going {
            result = travel.step(deltaTime: 0.1, reads: Self.reads(player: Self.home))
        }
        #expect(result == .resetAI)
        #expect(travel.stage == .recovering)
        #expect(travel.point.z == Self.home.z + 1000)
        #expect(travel.step(deltaTime: 0.1, reads: Self.reads(player: Self.home)) == .going)
        #expect(travel.stage == .flying)
        #expect(travel.point.x == Self.home.x && travel.point.y == Self.home.y)
    }

    @Test func queuedLoadsSlowThePoint() {
        #expect(RiddenDragonTravel.loadingFactor(queued: 0) == 1.5)
        #expect(RiddenDragonTravel.loadingFactor(queued: 125) == 0.625)
        #expect(RiddenDragonTravel.loadingFactor(queued: 900) == 0.25)
    }
}
