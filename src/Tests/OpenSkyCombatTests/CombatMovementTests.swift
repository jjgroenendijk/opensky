// The close branch of the movement loop: closing in, taking a place, and what follows an
// advance without a path. Rules: docs/skyrim/combat/movement.md.

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd
import Testing

@MainActor
struct CombatMovementTests {
    private typealias Fixture = CombatMoveLoopFixture

    @Test func theSwordOfTheTableGivesItsDistances() {
        let distances = Fixture(distance: 500).inputs.distances
        #expect(distances.reach == 133.75)
        #expect(distances.greatest == 169)
        #expect(!distances.isRanged)
    }

    @Test func anArcFollowsTheBodyAndTheDistance() {
        let body = CombatPlaceBody(halfSide: 30)
        #expect(abs(body.halfWidth(at: 250) - 0.24) < 0.001)
        #expect(abs(CombatPlaceBody(halfSide: 0).halfWidth(at: 10000) * 180 / .pi - 5) < 0.001)
        #expect(CombatPlaceBody(halfSide: 500).halfWidth(at: 1) == .pi / 2)
        var place = CombatPlaceInputs()
        #expect(place.isOutOfPosition(0))
        place.own = CombatPlaceBook.Arc(centre: 0, halfWidth: 0.24)
        #expect(!place.isOutOfPosition(0.16))
        #expect(place.isOutOfPosition(0.17))
    }

    @Test func twoFightersNeverBookOnePlace() {
        var book = CombatPlaceBook()
        let (first, second) = (ReferenceKey.generated(1), ReferenceKey.generated(2))
        let took = book.book(.init(centre: 3.1, halfWidth: 0.2), for: first)
        let refused = book.book(.init(centre: -3.1, halfWidth: 0.2), for: second)
        #expect(took && !refused)
        book.free(first)
        let free = book.book(.init(centre: -3.1, halfWidth: 0.2), for: second)
        #expect(free)
        book.keep { $0 == first }
        #expect(book.arcs.isEmpty)
    }

    @Test func thePlacesComeNearestFirstAndTheOldArcPullsThemOver() {
        var place = CombatPlaceInputs()
        place.body = CombatPlaceBody(halfSide: 16)
        let all = place.places(from: 0, away: 500, distance: 134)
        #expect(all.count == 24)
        #expect(all.first?.centre == 0)
        place.others = [.init(centre: 0, halfWidth: 0.3)]
        let left = place.places(from: 0.05, away: 500, distance: 134)
        #expect(left.count < 24)
        #expect((left.first?.centre ?? 0) > 0)
        place.own = .init(centre: -.pi / 2, halfWidth: 0.2)
        let pulled = place.places(from: 0.05, away: 150, distance: 134)
        #expect((pulled.first?.centre ?? 0) < 0)
        let given = CombatPlaceBook.Arc(centre: 0.5, halfWidth: 0.3)
        #expect(place.booked(given, standingOn: 0.4).centre == 0.4)
        #expect(place.booked(given, standingOn: 0.1).centre == 0.5)
    }

    @Test func outOfRangeTheFighterAdvancesToAPlaceAndEndsBesideAStillTarget() {
        var fight = Fixture(distance: 500)
        let order = fight.walk()
        #expect(order?.kind == .advance)
        #expect(order?.way == .place(distance: 133.75))
        #expect(order?.pace == .run)
        fight.inputs.actorPosition = SIMD3(130, 0, 0)
        fight.inputs.targetVelocity = SIMD3(0, 6, 0)
        _ = fight.step()
        #expect(fight.loop.move?.kind == .advance)
        fight.inputs.targetVelocity = .zero
        #expect(fight.step().stops)
        #expect(fight.loop.move == nil)
    }

    @Test func aPlaceHeldInRangeKeepsAFighterWhoseTargetLeaves() {
        var fight = Fixture(distance: 160)
        fight.inputs.targetVelocity = SIMD3(-100, 0, 0)
        #expect(fight.walk(limit: 0.5) == nil)
        fight.inputs.place.own = nil
        #expect(fight.walk(limit: 0.5)?.kind == .advance)
    }

    /// The path is asked for every quarter second, for one second.
    @Test func anAdvanceWithoutAPathFailsAfterASecondAndTheFighterSurrounds() {
        var fight = Fixture(distance: 2000)
        var asked = 0
        var mark: Float?
        for _ in 0 ..< 60 where mark == nil {
            let step = fight.step()
            if step.order != nil {
                asked += 1
                fight.loop.note(accepted: false, retries: true)
            }
            mark = step.failedAdvance
        }
        #expect((4 ... 5).contains(asked))
        #expect(mark == 0.75 * 141, "the mark leaves out the bodies")
        let order = fight.walk()
        #expect(order?.kind == .surround)
        #expect(order?.pace == .run)
        #expect(abs((order?.points.first?.x ?? 0) - 389.75) < 0.01)
    }

    @Test func aMarkedTargetIsAskedForOnce() {
        var fight = Fixture(distance: 2000)
        _ = fight.step()
        fight.loop.note(accepted: false, retries: false)
        for _ in 0 ..< 18 {
            #expect(fight.step().order == nil)
        }
        #expect(fight.loop.move?.kind == .advance)
    }

    /// Inside the ring the surround fails, and the distant circle follows.
    @Test func insideTheRingTheFighterWalksAroundItsTarget() {
        var fight = Fixture(distance: 400) { $0.movement.distantCircleChance = 1 }
        let order = fight.walk(.distantCircle)
        #expect(order?.pace == .fastWalk)
        let points = order?.points ?? []
        #expect(points.count == 2)
        #expect(points.allSatisfy { abs(simd_length($0) - 400) < 0.1 && abs($0.y) >= 199 })
        #expect(points.first.map { $0.y * points[1].y < 0 } == true)
        fight = Fixture(distance: 400) { $0.movement.distantCircleChance = 1 }
        fight.inputs.moves.clipDrives = true
        #expect(fight.walk(.distantCircle) == nil)
    }

    @Test func theAreaOfTheTargetMustHoldTheRing() {
        var fight = Fixture(distance: 2000)
        fight.inputs.moves.targetArea = CombatSphere(centre: SIMD3(-1000, 0, 0), radius: 1100)
        #expect(fight.walk(.surround) == nil)
    }

    @Test func outOfPositionAFighterBooksWhereItStandsOrWalksToAPlace() {
        var fight = Fixture(distance: 130)
        fight.inputs.place.own = nil
        #expect(fight.step().booksHere)
        fight = Fixture(distance: 130)
        fight.inputs.place.own = nil
        fight.inputs.place.others = [.init(centre: 0, halfWidth: 0.1)]
        #expect(fight.walk()?.kind == .reposition)
    }

    /// The path is searched again only when the target went 32 units from the last goal.
    @Test func anAdvanceFollowsItsTarget() {
        var fight = Fixture(distance: 500)
        _ = fight.walk()
        fight.inputs.targetPosition = SIMD3(-20, 0, 0)
        for _ in 0 ..< 10 {
            #expect(fight.step().order == nil)
        }
        fight.inputs.targetPosition = SIMD3(-40, 0, 0)
        let orders = (0 ..< 7).compactMap { _ in fight.step().order }
        #expect(orders.map(\.kind) == [.advance])
        #expect(CombatPathFollow.interval(at: 1000) == 0.25)
        #expect(abs(CombatPathFollow.interval(at: 2048) - 0.70) < 0.01)
        #expect(CombatPathFollow.interval(at: 9000) == 2.5)
    }

    @Test func aStyleSetsTheMovementAndStrafeSettings() {
        var tuning = CombatStyleTuning.neutral
        tuning.circleMultiplier = 1
        tuning.strafeMultiplier = 1
        let settings = CombatBehaviorSettings.standard.tuned(by: tuning)
        #expect(settings.movesByStyle)
        #expect(settings.movement.distantCircleChance == 0.75)
        #expect(settings.movement.distantCircleAngle.max == 90)
        #expect(settings.strafe.chance == 0.75)
        #expect(!CombatBehaviorSettings.standard.movesByStyle)
    }

    @Test func theFaceStaysOnTheTargetOnlyNearIt() {
        var fight = Fixture(distance: 2000)
        #expect(fight.loop.facesTarget(fight.inputs))
        _ = fight.walk()
        #expect(!fight.loop.facesTarget(fight.inputs))
        fight.inputs.actorPosition.x = 768 + 28
        #expect(fight.loop.facesTarget(fight.inputs))
    }
}
