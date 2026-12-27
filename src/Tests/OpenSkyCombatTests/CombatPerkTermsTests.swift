// The perk entry points of a weapon hit, over a fake world whose perks scale or
// add to each entry point's value.

@testable import OpenSkyActorsInterface
@testable import OpenSkyCombat
@testable import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import simd
import Testing

@MainActor
struct CombatPerkTermsTests {
    private static let guardKey = ReferenceKey.generated(1)

    private static func coordinator(
        _ world: FakeCoordinatorWorld, items: ItemDefinitionStore? = nil
    ) -> CombatCoordinator {
        CombatCoordinator(
            world: world,
            data: CombatSessionData(combat: .synthetic, archery: .synthetic, items: items)
        )
    }

    private static func detected() -> FakeCoordinatorWorld {
        let world = FakeCoordinatorWorld()
        world.detects[guardKey] = [.player]
        return world
    }

    private static let sword = CombatBlow(
        attacker: .player, weapon: FormID(0x0123), handType: .sword, baseDamage: 10
    )

    /// Both sides' damage perks scale the blow; `Calculate Weapon Damage` adds to the base.
    @Test func bothSidesDamagePerksScaleTheBlow() {
        let world = Self.detected()
        world.perkFactors[.modAttackDamage] = 1.5
        world.perkFactors[.modIncomingDamage] = 0.5
        world.perkAddends[.calculateWeaponDamage] = 20
        let strike = Self.coordinator(world).shared.strikes.strike(Self.sword, on: Self.guardKey)

        #expect(strike.damage == 22.5)
        #expect(world.perkQuestions[.modAttackDamage]?[.target] == Self.guardKey)
        #expect(world.perkQuestions[.modIncomingDamage]?[.perkOwner] == Self.guardKey)
        #expect(world.perkQuestions[.modIncomingDamage]?[.attacker] == .player)
    }

    /// The chance starts at 0, so only a perk makes a critical; its damage is added last.
    @Test func aCriticalNeedsAPerkAndAddsItsDamage() {
        let world = Self.detected()
        let coordinator = Self.coordinator(world)
        #expect(!coordinator.shared.strikes.strike(Self.sword, on: Self.guardKey).isCritical)

        world.perkAddends[.calculateCriticalChance] = 100
        world.perkAddends[.calculateCriticalDamage] = 7
        let strike = coordinator.shared.strikes.strike(Self.sword, on: Self.guardKey)

        #expect(strike.isCritical)
        #expect(strike.damage == 17)
    }

    /// A weapon bash of 10 at Block 50 is 3 for the player, and its attack data halves it. A
    /// critical hit adds nothing.
    @Test func aBashTakesTheBashPerk() throws {
        let world = Self.detected()
        let block = try #require(ActorValueIdentity.index(named: "Block"))
        world.values[.player] = [block: 50]
        var attack = RaceAttack.Properties()
        attack.damageMultiplier = 0.5
        world.attackDatas[.player] = [CombatGraphNames.bashStart: attack]
        world.perkFactors[.modBashingDamage] = 2
        world.perkAddends[.calculateCriticalChance] = 100
        world.perkAddends[.calculateCriticalDamage] = 7
        var bash = Self.sword
        bash.kind = .bash
        let strike = Self.coordinator(world).shared.strikes.strike(bash, on: Self.guardKey)

        #expect(abs((strike.damage ?? 0) - 3) < 1e-4)
        #expect(strike.isCritical)
        #expect(strike.sneakMultiplier == 1)
    }

    @Test func aPowerAttackAndTheStaggerTakeTheirPerks() {
        let world = Self.detected()
        world.perkFactors[.modPowerAttackDamage] = 1.25
        world.perkFactors[.modTargetStagger] = 2
        world.perkFactors[.modIncomingStagger] = 0.25
        var power = Self.sword
        power.kind = .power
        let strike = Self.coordinator(world).shared.strikes.strike(power, on: Self.guardKey)

        #expect(strike.damage == 12.5)
        #expect(strike.staggerMultiplier == 0.5)
    }

    /// The attacker's `Mod Target Damage Resistance` scales the target's rating.
    @Test func theAttackerCutsTheTargetsArmour() throws {
        let world = Self.detected()
        let damageResist = try #require(ActorValueIdentity.index(named: "Damage Resist"))
        world.values[Self.guardKey] = [damageResist: 100]
        let items = try ItemDefinitionStore(file: SpellStoreFixture.plugin(records: []))
        let coordinator = Self.coordinator(world, items: items)
        let armor = CombatShared.CombatArmor(shared: coordinator.shared)
        let full = armor.armorFraction(of: Self.guardKey, against: Self.sword)
        world.perkFactors[.modTargetDamageResistance] = 0.5
        let halved = armor.armorFraction(
            of: Self.guardKey,
            against: Self.sword
        )

        #expect(full > 0)
        #expect(abs(halved - full / 2) < 0.0001)
    }

    @Test func sweepIsAPerkAndASwingSpellLandsOnTheOwner() throws {
        let world = Self.detected()
        let coordinator = Self.coordinator(world)
        #expect(!coordinator.shared.perks.perkSweeps(Self.sword))
        world.perkAddends[.setSweepAttack] = 1
        #expect(coordinator.shared.perks.perkSweeps(Self.sword))

        let spell = try Self.spell()
        world.perkSpells[.applyWeaponSwingSpell] = spell
        coordinator.shared.perks.applyPerkSwingSpell(
            CombatBlow(attacker: Self.guardKey, handType: .sword), at: .player
        )
        #expect(world.spellHits.map(\.targets.first?.key) == [.player])
        #expect(world.perkQuestions[.applyWeaponSwingSpell]?[.attacker] == Self.guardKey)
    }

    /// An unarmed blow is not a combat hit; an armed one lands the perk's spell.
    @Test func aCombatHitSpellNeedsAWeapon() throws {
        let world = Self.detected()
        world.perkSpells[.applyCombatHitSpell] = try Self.spell()
        let coordinator = Self.coordinator(world)

        var fist = Self.sword
        fist.weapon = nil
        coordinator.shared.perks.applyPerkHitSpell(fist, on: Self.guardKey)
        #expect(world.spellHits.isEmpty)
        coordinator.shared.perks.applyPerkHitSpell(Self.sword, on: Self.guardKey)
        #expect(world.spellHits.map(\.targets.first?.key) == [Self.guardKey])
        #expect(world.spellHits.first?.payload.caster == .player)
    }

    /// Only the frame that enters sneak casts; staying crouched does not cast again.
    @Test func enteringSneakCastsTheSneakingSpellOnce() throws {
        let world = Self.detected()
        world.perkSpells[.applySneakingSpell] = try Self.spell()
        let coordinator = Self.coordinator(world)

        coordinator.notePlayerSneaking(false)
        coordinator.notePlayerSneaking(true)
        coordinator.notePlayerSneaking(true)
        #expect(world.spellHits.map(\.targets.first?.key) == [.player])
        coordinator.notePlayerSneaking(false)
        coordinator.notePlayerSneaking(true)
        #expect(world.spellHits.count == 2)
    }

    @Test func graphFlagsFollowThePassingPerksFrameByFrame() {
        let world = Self.detected()
        let coordinator = Self.coordinator(world)
        world.perkTexts[.setBooleanGraphVariable] = ["bPerkQuickShot", "bPerkQuickdraw"]
        #expect(coordinator.perkGraphFlagChanges() == [
            "bPerkQuickShot": true,
            "bPerkQuickdraw": true
        ])
        #expect(coordinator.perkGraphFlagChanges().isEmpty)
        world.perkTexts[.setBooleanGraphVariable] = ["bPerkQuickdraw"]
        #expect(coordinator.perkGraphFlagChanges() == ["bPerkQuickShot": false])
    }

    private static func spell() throws -> ResolvedSpell {
        let file = try SpellStoreFixture.plugin(records: SpellStoreFixture.effectRecords + [
            ESMFixture.record("SPEL", formID: 0x42, data: SpellStoreFixture.spellFields(
                editorID: "PerkTestSpell",
                name: "Perk Test Spell",
                spit: SpellFixture.spit(),
                effects: [SpellStoreFixture.EffectSpec(0x50, magnitude: 10)]
            ))
        ])
        return try #require(SpellStore(plugins: [("Base.esm", file)])
            .spell(editorID: "PerkTestSpell"))
    }
}
