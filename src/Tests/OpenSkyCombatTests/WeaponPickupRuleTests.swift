// When a fighter looks for a weapon, and which one it takes
// (docs/skyrim/combat/weapon-pickup.md).

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd
import Testing

struct WeaponPickupRuleTests {
    @Test func aNearTargetHoldsBackOnlyAFighterWithSomethingInAHand() {
        var facts = WeaponSearchFacts()
        facts.targetDistance = 300
        #expect(!facts.mayLook)
        facts.targetDistance = 385
        #expect(facts.mayLook)
        facts.targetDistance = 300
        facts.holdsSomething = false
        #expect(facts.mayLook)
        facts.holdsSomething = true
        facts.secondsSinceDisarm = 1.9
        #expect(facts.mayLook)
        facts.secondsSinceDisarm = 2
        #expect(!facts.mayLook)
    }

    @Test func aMeleeFighterLooksNearAndEveryOtherOneFar() {
        var facts = WeaponSearchFacts()
        #expect(facts.greatestDistance == 768)
        facts.heldReach = 1025
        #expect(facts.greatestDistance == 2048)
        facts.heldReach = 141
        facts.targetIsUnreachable = true
        #expect(facts.greatestDistance == 2048)
        facts.targetIsUnreachable = false
        facts.holdsSomething = false
        #expect(facts.greatestDistance == 2048)
    }

    @Test func aFarWeaponBesideTheTargetIsSkipped() {
        let target = SIMD3<Float>(500, 0, 0)
        func isInReach(_ x: Float) -> Bool {
            WeaponPickup.isInReach(SIMD3(x, 0, 0), of: .zero, target: target, within: 768)
        }
        #expect(isInReach(250))
        #expect(!isInReach(300))
        #expect(isInReach(-700))
        #expect(!isInReach(-769))
        #expect(isInReach(760))
    }

    @Test func aWeaponMustScoreHalfAgainAsMuch() {
        #expect(!WeaponPickup.isWorthIt(15, over: 10))
        #expect(WeaponPickup.isWorthIt(15.1, over: 10))
        #expect(WeaponPickup.isWorthIt(0.1, over: 0))
    }

    @Test func aStaffNeedsChargeForThreeCasts() {
        #expect(WeaponPickup.hasCharge(nil, cost: 100))
        #expect(WeaponPickup.hasCharge(300, cost: 100))
        #expect(!WeaponPickup.hasCharge(299, cost: 100))
    }

    /// The worked example of the page: the second weapon costs 819 units more.
    @Test func aWeakerWeaponMustLieMuchNearer() {
        func chosen(_ first: Float?, _ second: Float?) -> Int? {
            WeaponPickup.chosen(scores: [10, 8]) { $0 == 0 ? first : second }
        }
        #expect(chosen(1000, 200) == 0)
        #expect(chosen(1000, 180) == 1)
        #expect(chosen(nil, 2000) == 1)
        #expect(chosen(nil, nil) == nil)
    }

    @Test func theWaitDependsOnHowThePickUpEnded() {
        var state = CombatPickupState()
        state.end(succeeded: true)
        #expect(state.untilSearch == 15)
        state.end(succeeded: false)
        #expect(state.untilSearch == 5)
        state.noteDisarm()
        #expect(state.untilSearch == 0.5)
        #expect(state.sinceDisarm == 0)
    }
}
