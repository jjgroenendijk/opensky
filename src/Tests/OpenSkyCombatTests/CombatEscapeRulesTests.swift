// The pure rules of a flight in a fight (docs/skyrim/combat/fleeing.md#the-flight-in-a-fight).

@testable import OpenSkyCombat
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

struct CombatEscapeRulesTests {
    @Test func theDoorOfTheLastHalfMinuteIsBarred() {
        let fled = CombatFledDoor(door: .generated(5), time: 100)
        #expect(fled.bars(.generated(5), now: 129))
        #expect(!fled.bars(.generated(5), now: 130))
        #expect(!fled.bars(.generated(6), now: 101))
    }

    @Test func theFleeLinesAreThreeToFiveSecondsApart() {
        var escape = CombatEscape(flees: true)
        let first = escape.linesUp(by: 0.1) { 0.5 }
        #expect(first)
        #expect(escape.untilLine == 4)
        let early = escape.linesUp(by: 3.9) { 0.5 }
        #expect(!early)
        let second = escape.linesUp(by: 0.2) { 0 }
        #expect(second)
        #expect(escape.untilLine == 3)
    }

    @Test func theFarPlaceIsTriedOnlyNearTheTarget() {
        let foe = SIMD3<Float>(5000, 0, 0)
        #expect(CombatFarPlace.estimate(from: .zero, target: foe, isIndoors: true) == nil)
        #expect(
            CombatFarPlace.estimate(from: .zero, target: foe, isIndoors: false)
                == .away(from: foe, distance: 9096)
        )
        let near = SIMD3<Float>(1000, 0, 0)
        #expect(
            CombatFarPlace.estimate(from: .zero, target: near, isIndoors: true)
                == .away(from: near, distance: 3048)
        )
    }

    @Test func theHidingIsTestedAfterASecondAndThenEveryHalf() {
        var hiding = CombatHiding(startedAt: 0, yaw: 0)
        let tests = [Float(0.9), 0.2, 0.4, 0.2].map { hiding.advance(by: $0) }
        #expect(tests == [false, true, false, true])
    }

    @Test func aBlowOrANearFoeEndsTheHiding() {
        let hiding = CombatHiding(startedAt: 10, yaw: 0)
        var facts = CombatHiding.Facts()
        facts.sizes = 50
        #expect(!hiding.ends(facts))
        facts.attackedAt = 9
        #expect(!hiding.ends(facts))
        facts.attackedAt = 11
        #expect(hiding.ends(facts))

        facts.attackedAt = nil
        facts.distance = 300
        facts.distanceSoon = 300
        #expect(!hiding.ends(facts))
        facts.seesTarget = true
        #expect(hiding.ends(facts))
        facts.seesTarget = false
        facts.distance = 177
        #expect(hiding.ends(facts))
    }

    @Test func aFighterHidesWhileATargetThatShootsFacesIt() {
        var need = CombatHidingNeed()
        need.distance = 3000
        need.targetRange = 4000
        need.targetAngle = 0
        #expect(need.mustHide)
        need.targetAngle = CombatHidingNeed.shotAngle
        #expect(!need.mustHide)
        need.distance = 1000
        #expect(need.mustHide)
        need.targetRange = 150
        #expect(!need.mustHide)
        need.secondsSinceAttack = 0.5
        #expect(need.mustHide)
        need.secondsSinceAttack = 1.5
        #expect(!need.mustHide)
        need.isHiding = true
        #expect(need.mustHide)
    }

    @Test func confidenceRisesUpToFoolhardyAndNeverFromCowardly() {
        var nerve = CombatNerve()
        let unknown = nerve.raise()
        nerve.confidence = 0
        let cowardly = nerve.raise()
        nerve.confidence = 3
        let brave = nerve.raise()
        #expect(nerve.confidence == CombatNerve.foolhardy)
        let foolhardy = nerve.raise()
        #expect([unknown, cowardly, brave, foolhardy] == [false, false, true, false])
    }
}
