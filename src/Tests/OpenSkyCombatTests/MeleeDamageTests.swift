// Damage and the block formula, written out by hand
// (docs/skyrim/combat/melee-damage.md#the-block-formula).

@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyPhysics
import Testing

struct MeleeDamageTests {
    private let settings = CombatSettings.synthetic

    @Test func unblockedDamageIsTheWeaponsBaseDamage() {
        let weapon = MeleeWeaponProfile(damage: 24, reach: 1)

        let result = MeleeDamage.resolve(weapon: weapon, block: nil, settings: settings)

        #expect(result.base == 24)
        #expect(result.applied == 24)
        #expect(result.blockedFraction == 0)
        #expect(result.wasBlocked == false)
    }

    @Test func aTemperedWeaponHitsHarder() {
        let fine = MeleeWeaponProfile(damage: 7, reach: 1, weapon: FormID(0x12EB7))
            .tempered(level: 1)
        #expect(fine.damage == 7)
        #expect(fine.temperedDamage == 8)
        #expect(fine.weapon == FormID(0x12EB7))
        #expect(MeleeDamage.resolve(weapon: fine, block: nil, settings: settings).applied == 8)
        #expect(fine.tempered(level: 0) == fine)
    }

    /// S = 1 + 1.5 x 15 / 100 = 1.225, and 1.225 x 10 x 0.2 / 100 + 0.3 = 0.3245.
    @Test func aWeaponBlockFollowsTheFormula() {
        let weapon = MeleeWeaponProfile(damage: 10, reach: 1).tempered(level: 3)

        let result = MeleeDamage.resolve(weapon: weapon, block: .weapon, settings: settings)

        #expect(abs(result.blockedFraction - 0.3245) < 0.0001, "tempering does not count")
        #expect(abs(result.applied - weapon.temperedDamage * (1 - 0.3245)) < 0.001)
    }

    /// The page's example: a power attack of 15.4 on an iron shield at Block 40.
    @Test func aShieldTakesAThirdOfAPowerAttack() {
        let result = MeleeDamage.resolve(
            weapon: MeleeWeaponProfile(damage: 7, reach: 1),
            block: .shield(baseArmorRating: 20),
            settings: settings,
            blocker: MeleeBlocker(skill: 40),
            isPowerAttack: true,
            strike: WeaponStrike(damage: 15.4)
        )
        #expect(abs(result.blockedFraction - 0.514 * 0.66) < 0.0001)
        #expect(abs(result.applied - 10.18) < 0.01)
    }

    /// Shield Perks adds to the skill term, and a Block above 100 counts in full.
    @Test func shieldPerksAndAHighSkillCount() {
        let share = MeleeDamage.blockedFraction(
            attackerDamage: 0, block: .shield(baseArmorRating: 20), settings: settings,
            blocker: MeleeBlocker(skill: 200, shieldPerks: 0.5)
        )
        // (4 + 0.5) x 20 x 0.2 / 100 + 0.45
        #expect(abs(share - 0.63) < 0.0001)
    }

    @Test func theWeaponBranchScalesOnTheAttackersDamageNotTheBlockers() {
        let light = MeleeWeaponProfile(damage: 4, reach: 1)
        let heavy = MeleeWeaponProfile(damage: 40, reach: 1)

        let againstLight = MeleeDamage.resolve(
            weapon: light, block: .weapon, settings: settings
        )
        let againstHeavy = MeleeDamage.resolve(
            weapon: heavy, block: .weapon, settings: settings
        )

        // A heavier incoming weapon is blocked more effectively, which is the
        // reading UESP is explicit about and which looks like a bug until read.
        #expect(againstHeavy.blockedFraction > againstLight.blockedFraction)
    }

    /// The page's example: a power punch of 8 leaves 6.4.
    @Test func aPunchIsBlockedByTheFlatPartOnly() {
        let result = MeleeDamage.resolve(
            weapon: MeleeWeaponProfile(damage: 8, reach: 1),
            block: .weapon,
            settings: settings,
            isPowerAttack: true,
            isBareHanded: true
        )
        #expect(abs(result.blockedFraction - 0.198) < 0.0001)
        #expect(abs(result.applied - 6.4) < 0.02)
    }

    @Test func aBlockStopsAtMost85Percent() {
        let result = MeleeDamage.resolve(
            weapon: MeleeWeaponProfile(damage: 1000, reach: 1), block: .weapon, settings: settings
        )
        #expect(result.blockedFraction == 0.85)
        #expect(abs(result.applied - 150) < 0.01)
    }

    @Test func theSettingsComeFromTheLoadOrder() throws {
        let store = try GameSettingFixture.store([
            "fArmorRatingMax": .float(3), "fPlayerMaxResistance": .float(50)
        ])
        let read = CombatSettings.resolve(store: store)
        #expect(read.armorRatingMax.value == 3 && read.maxResistance.value == 50)
        #expect(read.armorRatingBase.value == 1)
        #expect(MeleeDamage.blockedFraction(
            attackerDamage: 1000, block: .weapon, settings: read
        ) == 0.5)
    }

    @Test func aPowerAttackIsBlockedLessWell() {
        let weapon = MeleeWeaponProfile(damage: 10, reach: 1)

        let normal = MeleeDamage.resolve(
            weapon: weapon, block: .weapon, settings: settings
        )
        let power = MeleeDamage.resolve(
            weapon: weapon, block: .weapon, settings: settings, isPowerAttack: true
        )

        #expect(
            abs(
                power.blockedFraction
                    - normal.blockedFraction * settings.blockPowerAttackMult.value
            ) < 0.0001
        )
    }

    /// The perks scale the whole share, the flat part included, before the cap.
    @Test func thePerksScaleTheWholeShare() {
        let weapon = MeleeWeaponProfile(damage: 10, reach: 1)

        let plain = MeleeDamage.resolve(weapon: weapon, block: .weapon, settings: settings)
        let perked = MeleeDamage.resolve(
            weapon: weapon, block: .weapon, settings: settings
        ) { $0 * 1.5 }

        #expect(abs(perked.blockedFraction - plain.blockedFraction * 1.5) < 0.0001)
    }

    @Test func nonFiniteInputsClampRatherThanPropagate() {
        let broken = MeleeWeaponProfile(damage: .nan, reach: 1)

        let result = MeleeDamage.resolve(weapon: broken, block: .weapon, settings: settings)

        #expect(result.base == 0)
        #expect(result.applied.isFinite)
        // A non-finite armour rating contributes nothing rather than
        // saturating the cap, so a broken record leaves the flat shield base.
        #expect(
            abs(MeleeDamage.blockedFraction(
                attackerDamage: 10,
                block: .shield(baseArmorRating: .infinity),
                settings: settings
            ) - settings.shieldBaseFactor.value) < 0.0001
        )
    }
}
