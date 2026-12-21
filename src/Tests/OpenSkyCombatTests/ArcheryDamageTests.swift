// Bow-plus-arrow damage and the draw-time curve. Expectations are written out
// by hand from UESP "Skyrim:Archery" (bow plus arrow damage) and "Skyrim:Weapons" (skill
// and perk multipliers), and from docs/skyrim/combat/archery.md#damage (the draw curve).

@testable import OpenSkyCombat
import OpenSkyCombatInterface
import Testing

struct ArcheryDamageTests {
    @Test func aFullDrawAddsTheBowAndTheArrow() {
        // Hunting bow 7 plus iron arrow 8 = 15, at the default skill 15:
        // 15 * (1 + 15/200) = 15 * 1.075 = 16.125.
        let result = ArcheryDamage.resolve(bowDamage: 7, arrowDamage: 8)

        #expect(result.bowDamage == 7)
        #expect(result.arrowDamage == 8)
        #expect(result.combinedBase == 15)
        #expect(result.drawFraction == 1)
        #expect(abs(result.applied - 16.125) < 0.0001)
    }

    @Test func theSkillTermIsOneHalfPercentPerPoint() {
        let novice = ArcheryDamage.resolve(bowDamage: 10, arrowDamage: 10, skill: 0)
        let master = ArcheryDamage.resolve(bowDamage: 10, arrowDamage: 10, skill: 100)

        #expect(abs(novice.applied - 20) < 0.0001)
        // 20 * (1 + 100/200) = 30.
        #expect(abs(master.applied - 30) < 0.0001)
    }

    @Test func aPartialDrawScalesTheWholeCombination() {
        let result = ArcheryDamage.resolve(
            bowDamage: 7, arrowDamage: 8, drawFraction: 0.35, skill: 0
        )

        #expect(abs(result.applied - 15 * 0.35) < 0.0001)
    }

    @Test func thePerkAndEnchantmentTermIsOneUntilM18SuppliesIt() {
        let plain = ArcheryDamage.resolve(bowDamage: 10, arrowDamage: 0, skill: 0)
        let perked = ArcheryDamage.resolve(
            bowDamage: 10, arrowDamage: 0, skill: 0, bonusMultiplier: 1.2
        )

        #expect(abs(plain.applied - 10) < 0.0001)
        #expect(abs(perked.applied - 12) < 0.0001)
    }

    // MARK: - The draw curve

    /// The power does not rise in the first 0.8 s, whatever the speed.
    @Test(arguments: [Float(0.5), 1, 4])
    func aShortHoldDealsTheMinimumThirtyFivePercent(speed: Float) {
        #expect(ArcheryDamage.drawFraction(heldSeconds: 0, speed: speed) == 0.35)
        #expect(ArcheryDamage.drawFraction(heldSeconds: 0.8, speed: speed) == 0.35)
    }

    /// At speed 1 the draw is full after 1.6667 s, at speed 0.5 after 0.8 + 1.7333 s.
    @Test func aLongHoldDealsFullDamage() {
        #expect(ArcheryDamage.drawFraction(heldSeconds: 1.67, speed: 1) == 1)
        #expect(ArcheryDamage.drawFraction(heldSeconds: 10, speed: 1) == 1)
        #expect(ArcheryDamage.drawFraction(heldSeconds: 2.5, speed: 0.5) < 1)
        #expect(ArcheryDamage.drawFraction(heldSeconds: 2.54, speed: 0.5) == 1)
    }

    /// 1.3 s at speed 1: 0.35 + 0.65 * 0.5 / 0.8667 = 0.725.
    @Test func thePowerRisesInAStraightLineBetweenThem() {
        let fraction = ArcheryDamage.drawFraction(heldSeconds: 1.3, speed: 1)

        #expect(abs(fraction - 0.725) < 0.0001)
    }

    /// A faster bow reaches full draw sooner, which is what makes the
    /// speed do anything at all.
    @Test func aFasterBowReachesFullDrawSooner() {
        // 1.1 s is past the full draw at speed 4 (1.017 s), and short of it at 0.5 (2.533 s).
        let slow = ArcheryDamage.drawFraction(heldSeconds: 1.1, speed: 0.5)
        let fast = ArcheryDamage.drawFraction(heldSeconds: 1.1, speed: 4)

        #expect(fast > slow)
        #expect(fast == 1)
    }

    @Test func aNonPositiveSpeedFallsBackToOne() {
        let zero = ArcheryDamage.drawFraction(heldSeconds: 2, speed: 0)
        let one = ArcheryDamage.drawFraction(heldSeconds: 2, speed: 1)

        #expect(zero == one)
    }

    @Test func nonFiniteInputsProduceNoDamageRatherThanNaN() {
        let result = ArcheryDamage.resolve(
            bowDamage: .nan, arrowDamage: .infinity, drawFraction: .nan, skill: .nan
        )

        #expect(result.bowDamage == 0)
        #expect(result.arrowDamage == 0)
        #expect(result.applied == 0)
        #expect(ArcheryDamage.drawFraction(heldSeconds: .nan, speed: .nan) == 0.35)
    }

    @Test func theDrawFractionIsClampedIntoZeroToOne() {
        let over = ArcheryDamage.resolve(bowDamage: 10, arrowDamage: 0, drawFraction: 5, skill: 0)
        let under = ArcheryDamage.resolve(bowDamage: 10, arrowDamage: 0, drawFraction: -5, skill: 0)

        #expect(abs(over.applied - 10) < 0.0001)
        #expect(under.applied == 0)
    }
}
