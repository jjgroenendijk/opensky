// The flanking branch of the movement loop: the stalk, then the flank, chase, flank distant,
// and watch. Rules: docs/skyrim/combat/movement.md#flanking.

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import simd
import Testing

@MainActor
struct CombatFlankingTests {
    private typealias Fixture = CombatMoveLoopFixture

    private static func flanker(distance: Float, stalkSeconds: Float = 0.5) -> Fixture {
        var tuning = CombatStyleTuning.neutral
        tuning.flanks = true
        return Fixture(distance: distance, style: tuning) {
            $0.flank?.stalkSeconds = stalkSeconds
        }
    }

    @Test func theFlagAndTheCloseRangeValuesSetTheLoop() throws {
        let style = try CombatStyle(record: ESMFixture.record("CSTY", fields: [
            ("CSCR", ESMFixture.f32(0.2, 0.2, 0.5, 1)), ("DATA", ESMFixture.u32(0x02))
        ]))
        let tuning = CombatStyleTuning(style: style)
        #expect(tuning.flanks)
        let flank = CombatBehaviorSettings.standard.tuned(by: tuning).flank
        #expect(flank?.flankDistance == 512)
        #expect(flank?.stalkSeconds == 10)
        #expect(CombatBehaviorSettings.standard.tuned(by: .neutral).flank == nil)
        let limits = try #require(flank)
        #expect(limits.angleLimit(beyondReach: 384) == nil)
        #expect(abs((limits.angleLimit(beyondReach: 704) ?? 0) - 20 * .pi / 180) < 0.001)
        #expect(abs((limits.angleLimit(beyondReach: 5000) ?? 0) - 30 * .pi / 180) < 0.001)
    }

    @Test func aStalkWalksOnlyAtTheGreatestRangeAndEndsInAFlank() {
        var fight = Self.flanker(distance: 160, stalkSeconds: 1)
        #expect(fight.step().order?.way == .stand)
        #expect(fight.step().order == nil)
        fight.inputs.actorPosition.x = 170
        let order = fight.step().order
        #expect(order?.kind == .stalk && order?.pace == .jog)
        #expect(order?.points == [SIMD3(133.75, 0, 0)])
        fight.loop.note(accepted: true, retries: true)
        fight.inputs.pathPoint = SIMD3(133.75, 0, 0)
        fight.isAttacking = true
        _ = fight.step(1)
        #expect(fight.loop.move?.kind == .stalk, "an attack keeps it past its time")
        fight.isAttacking = false
        #expect(fight.walk()?.kind == .flank)
    }

    /// Near the target the path swings to the far side; six ways are tried.
    @Test func aFlankSwingsRoundTheTargetBeforeItTurnsIn() throws {
        var fight = Self.flanker(distance: 400, stalkSeconds: 0)
        let orderWalk = fight.walk(.flank)
        let order = try #require(orderWalk)
        guard case let .round(ways) = order.way else {
            Issue.record("a flank goes round")
            return
        }
        #expect(ways.count == 6)
        #expect(ways.allSatisfy { $0.goal.x < -120 && abs(simd_length($0.goal) - 133.75) < 0.1 })
        #expect(ways.allSatisfy { way in way.via.allSatisfy { simd_length($0) > 330 } })
        #expect(!order.pacesByDistance || order.pace?.sprints == false)
        let far = Self.flanker(distance: 3000).inputs
        let settings = try #require(fight.settings.flank)
        let turns = CombatFlankPath.ways(far, settings: settings).map {
            abs(atan2f($0.goal.y, $0.goal.x)) * 180 / .pi
        }
        #expect(turns.allSatisfy { (14.9 ... 45.1).contains($0) })
    }

    @Test func aFailedFlankLeadsToTheChaseTheDistantFlankAndTheWatch() {
        var fight = Self.flanker(distance: 1000)
        var kinds: [CombatMoveOrder.Kind] = []
        while kinds.count < 4 {
            guard let order = fight.step().order else { continue }
            kinds.append(order.kind)
            if order.way != .stand {
                fight.loop.note(accepted: false, retries: true)
            }
        }
        #expect(kinds == [.flank, .chase, .flankDistant, .watch])
        _ = fight.step(0.9)
        #expect(fight.loop.move?.kind == .watch)
        _ = fight.step(0.2)
        #expect(fight.loop.move == nil)
    }

    @Test func aChaseInRangeIsDoneWithoutAStep() {
        var fight = Self.flanker(distance: 150, stalkSeconds: 0)
        var booked = false
        for _ in 0 ..< 10 where !booked {
            let step = fight.step()
            booked = step.booksHere
            if step.order.map({ $0.way != .stand }) == true {
                fight.loop.note(accepted: false, retries: true)
            }
        }
        #expect(booked)
    }
}
