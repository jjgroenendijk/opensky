// Power attacks and bashes: a held press becomes a power attack and pays
// stamina, the guard turns a press into a bash, and both change the hit.
// Numbers from UESP "Skyrim:Combat" and "Skyrim:Block".

import Foundation
@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
import OpenSkyCombatFixtures
@testable import OpenSkyCombatInterface
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyPhysics
import OpenSkyProgressionInterface
import simd
import Testing

@MainActor
struct MeleePowerAttackTests {
    @Test func aTapSwingsAndAHoldPowersUp() {
        var hold = MeleeHold()
        hold.pressed(asBash: false)
        #expect(hold.advance(held: false, deltaTime: 0.1) == .tapped(.normal))
        hold.pressed(asBash: false)
        #expect(hold.advance(held: true, deltaTime: 0.2) == nil)
        #expect(hold.advance(held: true, deltaTime: 0.2) == .held(.power))
        hold.startedPowerAttack(coolDown: 1)
        hold.pressed(asBash: false)
        #expect(hold.advance(held: true, deltaTime: 0.4) == .tapped(.normal))
        hold.pressed(asBash: true)
        #expect(hold.advance(held: true, deltaTime: 0.4) == .held(.powerBash))
    }

    /// The INI delay replaces the 0.3 s, and a reset keeps it.
    @Test func theHoldDelayComesFromTheSettings() {
        let runtime = MeleeCombatRuntimeTests.runtime(world: FakeMeleeWorld(), damage: 10)
        runtime.powerAttacks.holdDelay = 0.5
        runtime.reset()
        runtime.hold.pressed(asBash: false)
        let early = runtime.hold.advance(held: true, deltaTime: 0.4)
        let late = runtime.hold.advance(held: true, deltaTime: 0.2)
        #expect(early == nil)
        #expect(late == .held(.power))
    }

    @Test func theHoldDelayIsReadFromTheINIFiles() {
        func delay(_ text: String) -> Float {
            PowerAttackSettings.holdDelay(in: INISettings(sources: [INISettingsSource(
                name: "Skyrim.ini", file: INIFile(data: Data(text.utf8))
            )]))
        }
        #expect(delay("[Display]\nx=1") == 0.3)
        #expect(delay("[Any]\nfInitialPowerAttackDelay=0.45") == 0.45)
        #expect(delay("[Any]\nfInitialPowerAttackDelay=fast") == 0.3)
    }

    /// In steps of 0.125 s the delay ends at 0.375 s, then every 2 s. Release adds nothing.
    @Test func aLongHoldRepeatsPowerAttacksEveryTwoSeconds() {
        var hold = MeleeHold()
        hold.pressed(asBash: false)
        var fired: [Int: MeleeHoldOutcome] = [:]
        for frame in 1 ... 36 {
            if let outcome = hold.advance(held: true, deltaTime: 0.125) {
                fired[frame] = outcome
            }
        }
        #expect(fired == [3: .held(.power), 19: .repeated(.power), 35: .repeated(.power)])
        #expect(hold.advance(held: false, deltaTime: 0.1) == nil)
        #expect(hold.pending == nil)
    }

    /// A 0-weight weapon costs (20 + 0) * 2 = 40. The second power attack is not paid for.
    @Test func aRepeatWithoutStaminaStartsNothing() {
        let world = FakeMeleeWorld()
        world.stamina = 40
        let runtime = MeleeCombatRuntimeTests.runtime(world: world, damage: 10)
        runtime.weapon = MeleeWeaponProfile(damage: 10, reach: 1, handType: .sword)
        runtime.finishDraw()

        runtime.acceptFrame(MeleeIntent(attack: true, attackHeld: true, deltaTime: 0.4))
        #expect(world.staminaPaid.isEmpty, "the hit frame pays, not the start")
        runtime.handleGraphEvents([
            CombatGraphNames.attackPowerStartInPlace, CombatGraphNames.hitFrame,
            CombatGraphNames.attackStop
        ])
        #expect(world.staminaPaid == [40])
        runtime.acceptFrame(MeleeIntent(attackHeld: true, deltaTime: 2.1))

        let starts = world.raised.filter(CombatGraphNames.strikeStarts.contains)
        #expect(starts == [CombatGraphNames.attackPowerStartInPlace])
    }

    @Test func theDirectionPicksThePowerAttackEvent() {
        #expect(MeleePowerDirection(moveForward: 1, moveRight: 0).eventName
            == CombatGraphNames.attackPowerStartForward)
        #expect(MeleePowerDirection(moveForward: 0, moveRight: -1).eventName
            == CombatGraphNames.attackPowerStartLeft)
        #expect(MeleePowerDirection(moveForward: 0, moveRight: 0).eventName
            == CombatGraphNames.attackPowerStartInPlace)
    }

    /// A 10-weight weapon: (20 + 10) * 2 = 60 stamina. Only the race's attack data makes
    /// the hit stronger, and this world has none.
    @Test func aHeldPressPaysStaminaAndStartsAPowerAttack() {
        let world = FakeMeleeWorld()
        world.targets = [MeleeTarget(key: .generated(1), feet: SIMD3(80, 0, 0))]
        world.stamina = 100
        let runtime = MeleeCombatRuntimeTests.runtime(world: world, damage: 10)
        runtime.weapon = MeleeWeaponProfile(damage: 10, reach: 1, handType: .sword, weight: 10)
        runtime.finishDraw()

        runtime.acceptFrame(MeleeIntent(attack: true, attackHeld: true, deltaTime: 0.1))
        runtime.acceptFrame(MeleeIntent(attackHeld: true, deltaTime: 0.25))
        runtime.handleGraphEvents([
            CombatGraphNames.attackPowerStartInPlace, CombatGraphNames.hitFrame
        ])

        #expect(world.raised.contains(CombatGraphNames.attackPowerStartInPlace))
        #expect(!world.raised.contains(CombatGraphNames.attackStart))
        #expect(world.staminaPaid == [60])
        #expect(world.damage == [.generated(1): 10])
        #expect(runtime.trace.last?.kind == .power)
        // The power attack teaches the weapon skill and says how it was used.
        #expect(world.skillUses.first?.action == .weaponHit(.sword))
        #expect(world.skillUses.first?.advanceAction == .powerAttack)
    }

    /// `IsAttackType` reads the `ATKD` keyword of the attack the press started.
    @Test func theAttackTypeIsTheRaceAttacksKeyword() {
        let world = FakeMeleeWorld()
        var attack = RaceAttack.Properties()
        attack.attackType = FormID(0x914E8)
        world.attacks = [CombatGraphNames.attackPowerStartInPlace: attack]
        let runtime = MeleeCombatRuntimeTests.runtime(world: world, damage: 10)
        runtime.finishDraw()

        runtime.acceptFrame(MeleeIntent(attack: true, attackHeld: true, deltaTime: 0.4))
        #expect(runtime.actionFacts.attackType == nil)
        runtime.handleGraphEvents([CombatGraphNames.attackPowerStartInPlace])
        #expect(runtime.actionFacts.attackType == FormID(0x914E8))
    }

    @Test func withNoStaminaAHeldPressSwingsPlainly() {
        let world = FakeMeleeWorld()
        world.stamina = 0
        let runtime = MeleeCombatRuntimeTests.runtime(world: world, damage: 10)
        runtime.finishDraw()

        runtime.acceptFrame(MeleeIntent(attack: true, attackHeld: true, deltaTime: 0.4))

        #expect(world.raised.contains(CombatGraphNames.attackStart))
        #expect(runtime.strikeKind == .normal)
    }

    @Test func aPressWithTheGuardUpBashes() {
        let world = FakeMeleeWorld()
        world.targets = [MeleeTarget(key: .generated(1), feet: SIMD3(80, 0, 0))]
        world.shieldRating = 20
        let runtime = MeleeCombatRuntimeTests.runtime(world: world, damage: 10)
        runtime.finishDraw()

        runtime.acceptFrame(MeleeIntent(attack: true, block: true))
        runtime.handleGraphEvents([CombatGraphNames.bashStart, CombatGraphNames.hitFrame])

        #expect(world.raised.contains(CombatGraphNames.bashStart))
        #expect(world.staminaPaid == [35])
        // A shield bash teaches Block `fShieldBashSkillUseBase`, not the weapon skill.
        #expect(world.skillUses.first?.action == .bash)
        #expect(world.skillUses.first?.amount == 5)
        #expect(world.skillUses.first?.advanceAction == .bash)
        #expect(world.poisonHits.isEmpty, "a bash never carries the poison")
    }

    /// A weapon of 10 and a shield of 20, both at Block 50 for the player.
    @Test func bashDamageFollowsTheBlockSkill() {
        let settings = PowerAttackSettings.vanilla
        let weapon = 10 * settings.weaponBash.factor(blockSkill: 50, isPlayer: true)
        #expect(abs(weapon - 3) < 1e-5)
        let shield = 20 * settings.shieldBash.factor(blockSkill: 50, isPlayer: true)
        #expect(abs(shield - 3.5) < 1e-5)
        let npcShield = 20 * settings.shieldBash.factor(blockSkill: 0, isPlayer: false)
        #expect(abs(npcShield - 1) < 1e-5)
    }

    /// Fists count as 1 of weight: (20 + 1) * 2 = 42. The multiplier comes after the perks.
    @Test func aHitFrameCostsByKindAndTheRightHand() {
        let settings = PowerAttackSettings.vanilla
        let sword = MeleeWeaponProfile(damage: 1, reach: 1, handType: .sword, weight: 10)
        func cost(_ kind: MeleeStrikeKind, _ weapon: MeleeWeaponProfile) -> Float {
            settings.hitFrameStamina(kind, rightHand: weapon, multiplier: 0.5) { $0 - 10 }
        }
        #expect(cost(.normal, sword) == 0)
        #expect(cost(.bash, sword) == 17.5)
        #expect(cost(.powerBash, sword) == 27.5)
        #expect(cost(.power, sword) == 25)
        #expect(cost(.power, .unarmed) == 16)
    }

    @Test func settingsComeFromTheLoadOrder() throws {
        let store = try GameSettingFixture.store([
            "fStaminaBashBase": .float(20),
            "fWeaponBashMax": .float(0.4)
        ])
        let settings = PowerAttackSettings.resolve(store: store)
        #expect(settings.bashStamina == 20)
        #expect(settings.weaponBash.max == 0.4)
        #expect(settings.weaponBash.playerMax == 0.5)
        #expect(settings.powerAttackStamina(weight: 10) == 60)
    }

    /// `fVATSMeleeReachMult` doubles the player's reach while a kill camera plays.
    @Test func aKillCameraMultipliesTheStrikeReach() {
        let runtime = MeleeCombatRuntime(settings: .synthetic)
        var attacker = MeleeAttacker(
            key: .player, feet: SIMD3<Float>(), facing: 0, unarmedReach: 96
        )
        #expect(runtime.strikeReach(of: attacker) == 96)
        attacker.inKillCamera = true
        #expect(runtime.strikeReach(of: attacker) == 192)
    }
}
