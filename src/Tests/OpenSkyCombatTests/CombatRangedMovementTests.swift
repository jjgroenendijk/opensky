// The ranged branch of the movement loop. Rules: docs/skyrim/combat/ranged-movement.md.

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import simd
import Testing

@MainActor
struct CombatRangedMovementTests {
    private typealias Fixture = CombatMoveLoopFixture

    private static func archer(
        distance: Float, edit: (inout CombatBehaviorSettings) -> Void = { _ in }
    ) -> Fixture {
        var fight = Fixture(distance: distance, edit: edit)
        fight.holdsBow()
        return fight
    }

    @Test func theBandRunsFromTheMinimumToPastThePreferredDistance() {
        let band = CombatRangedBand(low: 284, high: 1308)
        #expect(band.holds(28, greatest: 4124) && !band.holds(27, greatest: 4124))
        #expect(band.holds(1820, greatest: 4124) && !band.holds(1821, greatest: 4124))
        #expect(!band.holds(1600, greatest: 1500))
    }

    @Test func outOfItsBandAnArcherWalksToItsRangeInShortParts() {
        var fight = Self.archer(distance: 3000)
        let order = fight.walk()
        #expect(order?.kind == .toRange)
        #expect(order?.points == [SIMD3(1308, 0, 0)])
        #expect(order?.pace == .fastWalk)
        #expect(fight.loop.facesTarget(fight.inputs))
        _ = fight.step(0.4)
        #expect(fight.loop.move?.kind == .toRange)
        _ = fight.step(0.2)
        #expect(fight.loop.move == nil, "straight forward fails the 20 degree rule")
        #expect(fight.step().order?.kind == .toRange, "the loop starts again without a wait")
    }

    @Test func tooNearAnArcherWalksBackToItsMinimum() {
        var fight = Self.archer(distance: 20)
        let order = fight.walk()
        #expect(order?.kind == .toRange)
        #expect(order?.points == [SIMD3(284, 0, 0)])
    }

    @Test func inItsBandAnArcherStrafesOrCircles() {
        var fight = Self.archer(distance: 1000) { $0.strafe.chance = 1 }
        let strafe = fight.walk()
        #expect(strafe?.kind == .strafe)
        #expect(strafe?.needsSight == true)
        let points = strafe?.points ?? []
        #expect(points.count == 2)
        #expect(points.allSatisfy { abs($0.x - 1000) < 0.01 && (96 ... 256).contains(abs($0.y)) })
        _ = fight.step(5)
        #expect(fight.loop.move?.kind == .strafe, "it lasts as long as its path")
        fight = Self.archer(distance: 1000) { $0.strafe.chance = 1 }
        fight.inputs.moves.movesSideways = false
        let circle = fight.walk()
        #expect(circle?.kind == .circle)
        #expect(circle?.booksGoal == false, "a ranged fighter books no place")
    }

    @Test func aBlockedLineLeadsToThreeSearchesAndThenAWait() {
        var fight = Self.archer(distance: 1000)
        fight.inputs.moves.blockedSeconds = 1.5
        #expect(fight.walk(limit: 0.5) == nil)
        fight.inputs.moves.blockedSeconds = 1.6
        fight.inputs.moves.unseenSeconds = 4
        fight.inputs.moves.ally = SIMD3(0, 900, 0)
        var kinds: [CombatMoveOrder.Kind] = []
        for _ in 0 ..< 20 {
            guard let order = fight.step().order else { continue }
            kinds.append(order.kind)
            fight.loop.note(accepted: false, retries: true)
        }
        #expect(kinds == [.stepAside, .searchPath, .goToAlly])
        #expect(fight.walk(limit: 3.5) == nil)
        #expect(fight.walk(limit: 1)?.kind == .stepAside)
    }

    @Test func aFighterThatSeesItsTargetAgainStopsOnTheWayToItsAlly() {
        var fight = Self.archer(distance: 1000)
        fight.inputs.moves.unseenSeconds = 4
        fight.inputs.moves.ally = SIMD3(0, 900, 0)
        #expect(fight.walk(.goToAlly)?.pace == .run)
        fight.inputs.moves.unseenSeconds = 0
        #expect(fight.step().stops)
    }

    @Test func aSpotLiesInRangeAndAwayFromTheTarget() {
        var search = CombatSpotSearch(leastDistance: 400, target: .zero, shotRange: 1000)
        #expect(search.accepts(SIMD3(500, 0, 0)))
        #expect(!search.accepts(SIMD3(300, 0, 0)) && !search.accepts(SIMD3(1100, 0, 0)))
        search.awayFrom = SIMD3(200, 0, 0)
        #expect(!search.accepts(SIMD3(500, 0, 0)) && search.accepts(SIMD3(-500, 0, 0)))
    }

    /// The branch is looked at every quarter second, also in the middle of a move.
    @Test func aNewWeaponChangesTheBranchAndGivesThePlaceBack() {
        var fight = Fixture(distance: 1000)
        let advance = fight.walk()
        #expect(advance?.kind == .advance)
        #expect(fight.loop.branch == .close)
        fight.holdsBow()
        let steps = (0 ..< 6).map { _ in fight.step() }
        #expect(fight.loop.branch == .ranged)
        #expect(steps.count { $0.freesPlace } == 1)
        // The bow reaches the target from here, so the walk ends before the branch changes.
        #expect(steps.contains { $0.stops })
    }

    @Test func theSightClockCountsUnseenAndBlockedTime() {
        var clock = CombatSightClock()
        for _ in 0 ..< 8 {
            clock.advance(by: 0.125, sees: false) { false }
        }
        #expect(clock.unseenSeconds == 1)
        #expect(clock.blockedSeconds == 1)
        clock.advance(by: 0.25, sees: true) { true }
        #expect(clock.unseenSeconds == 0 && clock.blockedSeconds == 0)
    }
}
