// The fortify term of the block formula: which actor values it sums, and that it moves
// the blocked fraction.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import Testing

struct CombatFortifyBonusTests {
    @Test func blockReadsItsOwnPair() throws {
        let block = try #require(ActorValueIdentity.index(named: "Block Modifier"))
        #expect(CombatFortifyBonus.block { $0 == block ? 50 : 0 } == 1.5)
    }

    /// An unreadable value contributes nothing rather than poisoning the sum, and
    /// a detrimental total below -100 points floors at zero instead of turning a
    /// hit into a heal.
    @Test func unreadableAndAbsurdValuesDegradeSafely() {
        #expect(CombatFortifyBonus.multiplier(of: [1, 2]) { _ in nil } == 1)
        #expect(CombatFortifyBonus.multiplier(of: [1]) { _ in .nan } == 1)
        #expect(CombatFortifyBonus.multiplier(of: [1]) { _ in -250 } == 0)
        #expect(CombatFortifyBonus.multiplier(of: []) { _ in 100 } == 1)
    }

    @Test func theBlockTermMovesTheBlockedFraction() {
        let weapon = MeleeWeaponProfile(damage: 20, reach: 1, handType: .sword)
        let plain = MeleeDamage.resolve(weapon: weapon, block: .weapon, settings: .synthetic)
        let fortified = MeleeDamage.resolve(
            weapon: weapon, block: .weapon, settings: .synthetic, bonusMultiplier: 1.5
        )
        #expect(fortified.blockedFraction > plain.blockedFraction)
        #expect(fortified.applied < plain.applied)
    }
}
