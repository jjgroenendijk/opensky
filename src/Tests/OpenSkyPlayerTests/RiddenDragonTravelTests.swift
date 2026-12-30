// The travel point of a ridden dragon carries out the one order that waits, and the flight
// mark ends at the centre.

@testable import OpenSkyPlayer
import OpenSkyWorldInterface
import simd
import Testing

struct RiddenDragonTravelTests {
    private static func reads(
        _ player: SIMD3<Float>, queued: Int = 0, isInjured: Bool = false
    ) -> RiddenTravelReads {
        RiddenTravelReads(player: player, queuedLoads: queued, isInjured: isInjured)
    }

    /// 1,750 units away with nothing to load, the order is carried out after about one second.
    @Test func aLandOrderWaitsUntilThePointIsClose() {
        let player = SIMD3<Float>(1750, 0, 300)
        var travel = RiddenDragonTravel(at: .zero)
        travel.give(.land, player: player)
        #expect(travel.waiting == .land)
        #expect(travel.patrolMarker == SIMD3(0, 0, 1300))
        var seconds: Float = 0
        var carriedOut: RiddenDragonOrder?
        while carriedOut == nil, seconds < 5 {
            carriedOut = travel.step(deltaTime: 0.01, reads: Self.reads(player), goal: .pinned)
            seconds += 0.01
        }
        #expect(carriedOut == .land)
        #expect(abs(seconds - 1) < 0.03)
        #expect(travel.waiting == nil && !travel.isFlightMarked)
    }

    @Test(arguments: [(Float(63), true), (64, false)])
    func aFlightWaitsOnlyFarFromThePoint(distance: Float, startsAtOnce: Bool) {
        var travel = RiddenDragonTravel(at: .zero)
        let player = SIMD3<Float>(distance, 0, 0)
        travel.give(.flight, player: player)
        #expect(travel.isFlightMarked == startsAtOnce)
        #expect(travel.waiting == (startsAtOnce ? nil : .flight))
        _ = travel.step(deltaTime: 0.01, reads: Self.reads(player), goal: .pinned)
        #expect(travel.isFlightMarked && travel.waiting == nil)
    }

    /// The point jumps onto the player during a flight and for an injured dragon.
    @Test func theFlightMarkAndAnInjuryMoveThePointAtOnce() {
        let player = SIMD3<Float>(50000, 0, 0)
        var injured = RiddenDragonTravel(at: .zero)
        injured.give(.land, player: player)
        let order = injured.step(
            deltaTime: 0.01, reads: Self.reads(player, isInjured: true), goal: .pinned
        )
        #expect(order == nil && injured.point == player, "the test runs before the point moves")
        let next = injured.step(
            deltaTime: 0.01, reads: Self.reads(player, isInjured: true), goal: .pinned
        )
        #expect(next == .land)

        var flying = RiddenDragonTravel(at: .zero)
        flying.give(.flight, player: .zero)
        flying.give(.land, player: player)
        #expect(flying.isFlightMarked, "a land order leaves the flight mark")
        _ = flying.step(deltaTime: 0.01, reads: Self.reads(player), goal: .pinned)
        let landing = flying.step(deltaTime: 0.01, reads: Self.reads(player), goal: .pinned)
        #expect(landing == .land && flying.isFlightMarked)
    }

    @Test func anAttackClearsAFlightAndLeavesALandOrder() {
        var travel = RiddenDragonTravel(at: .zero)
        travel.give(.flight, player: SIMD3(900, 0, 0))
        travel.clearFlight()
        #expect(travel.waiting == nil)
        travel.give(.flight, player: .zero)
        travel.give(.land, player: SIMD3(900, 0, 0))
        travel.clearFlight()
        #expect(travel.waiting == .land && !travel.isFlightMarked)
        travel.clear()
        #expect(travel.waiting == nil)
    }

    @Test func aFlightEndsWithThePointAtTheCentre() {
        var travel = RiddenDragonTravel(at: .zero)
        travel.give(.flight, player: .zero)
        travel.endFlight(at: SIMD3(513, 0, 0))
        #expect(travel.isFlightMarked)
        travel.endFlight(at: SIMD3(512, 0, 9000))
        #expect(!travel.isFlightMarked)
    }

    @Test func queuedLoadsSlowThePoint() {
        #expect(RiddenDragonTravel.loadingFactor(queued: 0, isLoading: false) == 1.5)
        #expect(RiddenDragonTravel.loadingFactor(queued: 0, isLoading: true) == 1)
        #expect(RiddenDragonTravel.loadingFactor(queued: 125, isLoading: true) == 0.625)
        #expect(RiddenDragonTravel.loadingFactor(queued: 900, isLoading: true) == 0.25)
        #expect(Self.reads(.zero, queued: 125).loadingFactor == 0.625)
    }

    /// Without an order the point moves flat toward its goal and takes the goal's height at once.
    @Test func withoutAnOrderThePointFollowsItsGoal() {
        var travel = RiddenDragonTravel(at: .zero)
        let far = Self.reads(SIMD3(90000, 0, 0))
        _ = travel.step(deltaTime: 1, reads: far, goal: .toward(SIMD3(5000, 0, 300)))
        #expect(travel.point == SIMD3(1050, 0, 300))
        _ = travel.step(deltaTime: 100, reads: far, goal: .toward(SIMD3(50000, 0, 300)))
        #expect(simd_distance(travel.point, SIMD3(1050 + 6144, 0, 300)) < 0.01)
        _ = travel.step(deltaTime: 1, reads: far, goal: .pinned)
        #expect(travel.point == far.player)
    }

    /// A player who enters a cell that is not loaded takes the point along, once per cell.
    @Test func anUnloadedCellTakesThePointToThePlayer() {
        var travel = RiddenDragonTravel(at: .zero)
        var reads = Self.reads(SIMD3(9000, 0, 0))
        reads.isPlayerCellLoaded = false
        _ = travel.step(deltaTime: 0, reads: reads, goal: .toward(.zero))
        #expect(travel.point == reads.player)
        _ = travel.step(deltaTime: 1, reads: reads, goal: .toward(.zero))
        #expect(travel.point.x == 9000 - 1050)
    }

    /// The worked example: 30 degrees up, 2,000 wanted, and nothing to load gives 1,525.
    @Test func aSteepPathLiftsTheSpeedCap() {
        let reads = Self.reads(.zero)
        #expect(reads.speedCap == 1050)
        let steep = RiddenDragonTravel.speed(wanted: 2000, cap: reads.speedCap, pitch: .pi / 6)
        #expect(abs(steep - 1525) < 0.1)
        #expect(RiddenDragonTravel.speed(wanted: 2000, cap: 1050, pitch: 0.2) == 1050)
        #expect(RiddenDragonTravel.speed(wanted: 800, cap: 1050, pitch: 1) == 800)
        var fast = Self.reads(.zero, queued: 250)
        #expect(fast.speedCap == 175)
        fast.isFastWorldspace = true
        #expect(fast.speedCap == 1400)
    }

    @Test func whatPinsThePointToThePlayer() {
        var orders = RiddenDragonOrders()
        #expect(!orders.isPinned(Self.reads(.zero)))
        #expect(orders.isPinned(Self.reads(.zero, isInjured: true)))
        orders.isLanding = true
        #expect(orders.isPinned(Self.reads(.zero)))
        orders.isAttacking = true
        #expect(!orders.isPinned(Self.reads(.zero)))
    }
}
