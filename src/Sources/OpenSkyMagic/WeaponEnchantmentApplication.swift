import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyInventoryInterface
public import OpenSkyMagicInterface
import simd

/// Applying one enchanted hit to the actors it reached.
///
/// A free enum over an `inout ActiveEffectRuntime` rather than a type of its own,
/// for the reason `SpellHitApplication` is one: the effect runtime is a value over
/// a shared store whose tally advances as it works, and a copy held here would grow
/// a tally the readout never sees.
@MainActor
public enum WeaponEnchantmentApplication {
    /// Spends `hit`'s charge unless it is paid, then applies its effects to each actor.
    /// - Parameters:
    ///   - owner: whoever swung, whose weapon copy holds the charge. Nil for a trap.
    ///   - cost: what the hit takes from the charge, or nil for the full cost.
    ///   - holders: each target's holder. A target with none is no longer resident.
    public static func apply(
        _ hit: WeaponEnchantmentHit,
        owner: ActorValueHolder?,
        cost: Float? = nil,
        holders: [ReferenceKey: ActorValueHolder],
        using runtime: inout ActiveEffectRuntime,
        settings: MagicAreaSettings = .documentedDefaults,
        resistances: ActorResistanceSettings = .documentedDefaults,
        inventory: (any InventoryAccess)? = nil
    ) -> WeaponEnchantmentReport {
        let profile = hit.profile
        let ledger = EnchantmentLedger(store: runtime.store, inventory: inventory)
        let charge: EnchantmentCharge
        if let owner, hit.isPaid {
            charge = ledger.charge(of: profile, on: owner)
        } else if let owner {
            guard let spent = ledger.spend(profile, cost: cost, on: owner) else {
                return unfired(profile, charge: ledger.charge(of: profile, on: owner))
            }
            charge = spent
        } else {
            charge = EnchantmentCharge(capacity: profile.capacity, costPerUse: 0)
        }
        var tally = SpellHitReport()
        runtime.application.enchantmentRecast = profile.extendsOnRecast
        runtime.application.weapon = profile.item
        defer {
            runtime.application.enchantmentRecast = nil
            runtime.application.weapon = nil
        }
        for target in hit.targets {
            guard let holder = holders[target.key] else { continue }
            var adjustments: [SpellMagnitudeAdjustment] = []
            var entryCount = 0
            var storedCount = 0
            for part in profile.parts {
                let reaching = SpellHitApplication.entries(
                    part.entries, reaching: target, settings: settings
                )
                guard !reaching.isEmpty else { continue }
                let scaled = SpellHitApplication.scale(
                    reaching, source: (part.plugin, false), on: holder, using: runtime,
                    resistances: resistances
                )
                storedCount += runtime.apply(
                    scaled.entries, fromPlugin: part.plugin, source: profile.source,
                    caster: hit.attacker, on: holder
                ).count
                adjustments += scaled.adjustments
                entryCount += scaled.entries.count
            }
            guard entryCount > 0 else { continue }
            tally.note(target: adjustments, entries: entryCount, stored: storedCount)
        }
        return WeaponEnchantmentReport(
            name: profile.name,
            charge: charge,
            didFire: true,
            entryCount: tally.entryCount,
            storedCount: tally.storedCount,
            adjustments: tally.adjustments
        )
    }

    private static func unfired(
        _ profile: ItemEnchantmentProfile, charge: EnchantmentCharge
    ) -> WeaponEnchantmentReport {
        WeaponEnchantmentReport(
            name: profile.name, charge: charge, didFire: false,
            entryCount: 0, storedCount: 0, adjustments: []
        )
    }

    /// Applies a hit that reached only `target`, or nothing when it is nil.
    static func apply(
        _ hit: WeaponEnchantmentHit,
        owner: ActorValueHolder?,
        target: ActorValueHolder?,
        using runtime: inout ActiveEffectRuntime,
        resistances: ActorResistanceSettings = .documentedDefaults
    ) -> WeaponEnchantmentReport {
        apply(
            hit,
            owner: owner,
            holders: target.map { [$0.key: $0] } ?? [:],
            using: &runtime,
            resistances: resistances
        )
    }
}
