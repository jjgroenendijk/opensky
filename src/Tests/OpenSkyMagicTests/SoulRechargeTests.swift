// Recharging an enchanted weapon: from the smallest filled gem that fills it, with
// Soul Squeezer's bonus, keeping a reusable gem, and Soul Siphon's share of a kill.
// Records are synthetic (`SoulGemFixture.rechargePlugin`).

import OpenSkyActorsInterface
import OpenSkyConditions
import OpenSkyFeaturesTesting
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyInventoryInterface
@testable import OpenSkyMagic
import OpenSkyMagicFixtures
@testable import OpenSkyMagicInterface
import OpenSkyProgressionInterface
import Testing

@MainActor
struct SoulRechargeTests {
    private typealias Gems = SoulGemFixture
    private static let trap = ReferenceKey.plugin(name: "base.esm", objectID: 0x0901)
    private static let victim = ReferenceKey.plugin(name: "base.esm", objectID: 0x0900)

    @MainActor
    private struct Session {
        let coordinator: MagicCoordinator
        let world: FakeMagicWorld
        let inventory: FakeInventory

        var charge: Float {
            coordinator.weaponEnchantments.enchantmentCharge(of: Gems.enchantedBlade, on: .player)?
                .remaining ?? -1
        }
    }

    /// The player wields the blade after `hits` hits and carries `gems`; `souls` fills
    /// one copy of a gem with a soul of that size.
    private func session(
        hits: Int, gems: [FormID], souls: [FormID: UInt8] = [:], skill: Float? = nil
    ) throws -> Session {
        let file = try Gems.rechargePlugin()
        let plugin = ActiveEffectFixture.pluginName
        let enchantments = EnchantmentStore(plugins: [(plugin, file)])
        let inventory = FakeInventory(baselines: InventoryBaselineResolver.build(
            from: file,
            enchantments: ItemEnchantmentResolver(store: enchantments, pluginName: plugin)
        ))
        for item in [Gems.enchantedBlade] + gems {
            try inventory.add(item, count: 1, to: .player)
        }
        for (gem, soul) in souls {
            inventory.editCopy(of: gem, in: .player, where: { _ in true }, { $0.soul = soul })
        }
        let equipment = FakeHandEquipment()
        equipment.worn = [Gems.enchantedBlade]
        let world = FakeMagicWorld()
        world.inventory = inventory
        world.equipment = equipment
        world.holders[Self.victim] = ActorValueHolder(
            key: Self.victim, subject: .actor(base: FormID(0x0F01)), cell: nil
        )
        var data = MagicSessionData()
        data.effects = MagicEffectsData(
            values: FixedActorValues(indexedValue: skill),
            store: MagicEffectStore(plugins: [(plugin, file)]),
            pluginName: plugin,
            conditionRegistry: ConditionFunctionRegistry()
        )
        data.enchantments = enchantments
        let coordinator = MagicCoordinator(world: world, data: data)
        let profile = try #require(coordinator.weaponEnchantments
            .enchantmentProfile(of: Gems.enchantedBlade))
        coordinator.withEffects { runtime in
            let ledger = EnchantmentLedger(store: runtime.store, inventory: inventory)
            for _ in 0 ..< hits {
                ledger.spend(profile, on: .player)
            }
        }
        return Session(coordinator: coordinator, world: world, inventory: inventory)
    }

    /// Two hits leave 120 missing: the petty soul fills it, so the grand gem is kept.
    @Test func theSmallestGemThatFillsTheWeaponIsUsedUp() throws {
        let trial = try session(
            hits: 2, gems: [Gems.petty, Gems.grandFilled], souls: [Gems.petty: 1]
        )
        #expect(trial.charge == Gems.bladeCapacity - 2 * Gems.bladeCostPerUse)
        let outcome = trial.coordinator.weaponRecharge.rechargeEquippedWeapon()
        guard case let .recharged(item, gem, charge) = outcome else {
            Issue.record("expected a recharge, got \(outcome)")
            return
        }
        #expect(item == Gems.enchantedBlade)
        #expect(gem == Gems.petty)
        #expect(charge.remaining == Gems.bladeCapacity)
        #expect(trial.inventory.count(of: Gems.petty, in: .player) == 0)
        #expect(trial.inventory.count(of: Gems.grandFilled, in: .player) == 1)
        #expect(trial.inventory.copies(of: Gems.enchantedBlade, in: .player) == [.plain])
    }

    /// Ten hits leave 600 missing. The petty soul is all there is, and entry point 49
    /// doubles it here, so 500 goes back.
    @Test func soulSqueezerAddsToTheSoul() throws {
        let trial = try session(hits: 10, gems: [Gems.petty], souls: [Gems.petty: 1])
        trial.world.perkFactors[.modSoulGemRecharge] = 2
        trial.coordinator.weaponRecharge.rechargeEquippedWeapon()
        #expect(trial.charge == 1400)
        #expect(trial.world.perkOwners[.modSoulGemRecharge] == .player)
    }

    @Test func aReusableGemEmptiesAndStays() throws {
        let trial = try session(hits: 2, gems: [Gems.petty], souls: [Gems.petty: 1])
        trial.world.reusableGems = [Gems.petty]
        trial.coordinator.weaponRecharge.rechargeEquippedWeapon()
        #expect(trial.inventory.copies(of: Gems.petty, in: .player) == [.plain])
        #expect(trial.coordinator.weaponRecharge.rechargeEquippedWeapon() == .nothingToRecharge)
    }

    @Test func theChargeButtonOffersEachFilledGem() throws {
        let trial = try session(hits: 2, gems: [Gems.petty], souls: [Gems.petty: 1])
        let blade = trial.coordinator.weaponEnchantments
        let offer = try #require(blade.rechargeOffer(for: Gems.enchantedBlade))
        #expect(offer.gems.count == 1)
        #expect(offer.currentPercent < 100)
        #expect(blade.recharge(Gems.enchantedBlade, gemIndex: 0))
        #expect(blade.chargePercent(of: Gems.enchantedBlade) == 100)
        #expect(trial.coordinator.journalStat("Soul Gems Used") == 1)
        #expect(blade.rechargeOffer(for: Gems.enchantedBlade) == nil)
        #expect(!blade.recharge(Gems.enchantedBlade, gemIndex: 0))
    }

    @Test func noFilledGemRechargesNothing() throws {
        let trial = try session(hits: 2, gems: [Gems.petty])
        #expect(trial.coordinator.weaponRecharge.rechargeEquippedWeapon() == .noFilledGem)
        #expect(trial.inventory.count(of: Gems.petty, in: .player) == 1)
    }

    /// A level 1 creature has a petty soul of 250; Soul Siphon's 0.05 of it is 12.5.
    @Test func soulSiphonFeedsTheKillersWeapon() throws {
        let trial = try session(hits: 10, gems: [])
        let traps = trial.coordinator.soulTrapping
        let blade = Gems.enchantedBlade
        traps.noteDeath(of: Self.victim, killer: .player, weapon: blade)
        #expect(trial.charge == 900)
        trial.world.perkValues[.modSoulPctCapturedToWeapon] = 0.05
        traps.noteDeath(of: Self.victim, killer: .player)
        traps.noteDeath(of: Self.victim, killer: .player, weapon: FormID(0x0ABC))
        #expect(trial.charge == 900, "only the weapon that dealt the blow is fed")
        traps.noteDeath(of: Self.victim, killer: .player, weapon: blade)
        #expect(trial.charge == 912.5)
        #expect(trial.world.perkOwners[.modSoulPctCapturedToWeapon] == .player)
    }

    /// A bow pays at launch, so its hit spends nothing more, and an empty one cannot pay.
    @Test func aPaidHitSpendsNothingMore() throws {
        let trial = try session(hits: 24, gems: [])
        let weapons = trial.coordinator.weaponEnchantments
        let profile = try #require(weapons.enchantmentProfile(of: Gems.enchantedBlade))
        #expect(weapons.payWeaponEnchantment(profile, by: .player))
        #expect(trial.charge == 0)
        var hit = WeaponEnchantmentHit(profile: profile, attacker: .player, targets: [])
        hit.isPaid = true
        #expect(weapons.applyWeaponEnchantment(hit)?.didFire == true)
        #expect(!weapons.payWeaponEnchantment(profile, by: .player))
        #expect(trial.charge == 0)
        #expect(weapons.payWeaponEnchantment(profile, by: Self.trap), "a trap holds no copy")
    }

    /// The blade's cost is manual, so skill leaves it at 60. An auto-calculated cost of
    /// 40 + 20 pays 0.5939 of the part with a school, then the perk halves the sum.
    @Test func skillAndPerksLowerAnAutoCalculatedCharge() throws {
        let trial = try session(hits: 0, gems: [], skill: 100)
        let weapons = trial.coordinator.weaponEnchantments
        let hits = MagicCoordinator.WeaponEnchantments.HitEffects(owner: weapons)
        var profile = try #require(weapons.enchantmentProfile(of: Gems.enchantedBlade))
        #expect(profile.effectCosts.isEmpty)
        #expect(hits.useCost(of: profile, by: .player) == Gems.bladeCostPerUse)
        profile.effectCosts = [
            ItemEnchantmentEffectCost(cost: 40, skill: 20),
            ItemEnchantmentEffectCost(cost: 20, skill: nil)
        ]
        #expect(abs(hits.useCost(of: profile, by: .player) - 43.756) < 0.01)
        trial.world.perkFactors[.modSpellCost] = 0.5
        #expect(abs(hits.useCost(of: profile, by: .player) - 21.878) < 0.01)
        #expect(trial.world.perkOwners[.modSpellCost] == .player)
    }
}
