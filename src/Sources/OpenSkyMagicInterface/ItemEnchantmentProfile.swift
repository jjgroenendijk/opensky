// One enchanted item, resolved once into everything the runtime needs, like
// `SpellPayload`. The casting type selects behavior: a constant effect is worn,
// a contact one fires on a hit, and a staff one is neither. The worn restriction
// is not enforced, because vanilla items break it (Gauldur Amulet;
// `EnchantmentRuntimeRealDataTests`). See docs/skyrim/magic/item-enchantments.md.

import Foundation
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// Effects whose `EFID` links and conditions are relative to one plugin.
nonisolated public struct ItemEnchantmentPart: Equatable, Sendable {
    public let plugin: String
    public let entries: [MagicItemEffect]

    public init(plugin: String, entries: [MagicItemEffect]) {
        self.plugin = plugin
        self.entries = entries
    }
}

/// One effect's share of an auto-calculated cost, and the skill that lowers it.
nonisolated public struct ItemEnchantmentEffectCost: Equatable, Sendable {
    public let cost: Float
    /// The actor value index of the effect's magic school, nil without one.
    public let skill: Int32?

    public init(cost: Float, skill: Int32?) {
        self.cost = cost
        self.skill = skill
    }
}

/// One enchanted item's enchantment, resolved.
nonisolated public struct ItemEnchantmentProfile: Equatable, Sendable {
    /// The WEAP or ARMO base record. What the charge and the worn effects are
    /// keyed by, and what a readout names.
    public let item: FormID
    /// The winning ENCH identity, which every applied effect is sourced to.
    public let enchantment: ReferenceKey
    /// The effect list, one part per plugin its effects are relative to. A
    /// made enchantment can combine bases from several plugins.
    public let parts: [ItemEnchantmentPart]
    /// FULL name or editor ID of the enchantment, for the readout. Never empty.
    public let name: String
    public let castingType: MagicEffectCastingType
    public let delivery: MagicEffectDelivery
    public let type: EnchantmentType
    /// The item's `EAMT`: the fully charged value. Zero on ARMO, which has no
    /// charge field at all.
    public let capacity: Float
    /// The enchantment's cost — what one use spends.
    public let costPerUse: Float
    /// The `FLST` of keywords the enchantment may be applied to, from the
    /// nearest link in the base chain. Carried for inspection only; see the file
    /// header for why it gates nothing here.
    public let wornRestriction: FormID?
    /// `ENIT` flag Extend Duration on Recast: a second hit restarts the running effect.
    public var extendsOnRecast = false
    /// What a destructible object takes from the enchantment of an arrow that strikes it.
    public var destructionDamage = ObjectHealthDamage()
    /// The shares of an auto-calculated cost. Empty for a manual cost, which no skill
    /// lowers; a made enchantment has one.
    public var effectCosts: [ItemEnchantmentEffectCost] = []

    /// Every effect of every part. Magnitudes are pre-resistance.
    public var entries: [MagicItemEffect] {
        parts.flatMap(\.entries)
    }

    /// The effects a worn item grants for as long as it is worn.
    public var isWorn: Bool {
        castingType == .constantEffect
    }

    /// The effects a landed hit delivers. Contact delivery, which is the only
    /// delivery a weapon enchantment has.
    public var isContact: Bool {
        delivery == .touch && !isWorn
    }

    /// Whether this is a staff enchantment, which neither of the two paths above
    /// carries out.
    public var isStaff: Bool {
        type == .staffEnchantment
    }

    /// A fully charged reading, which is what an item nothing has spent yet
    /// reads.
    public var fullCharge: EnchantmentCharge {
        EnchantmentCharge(capacity: capacity, costPerUse: costPerUse)
    }

    /// What one use costs when `multiplier` answers for each skill index.
    public func cost(multiplier: (Int32) -> Float) -> Float {
        guard !effectCosts.isEmpty else { return costPerUse }
        return effectCosts.reduce(0) { $0 + $1.cost * ($1.skill.map(multiplier) ?? 1) }
    }

    /// The charge with `remaining` left of it.
    public func charge(remaining: Float) -> EnchantmentCharge {
        EnchantmentCharge(capacity: capacity, remaining: remaining, costPerUse: costPerUse)
    }

    /// What the applied effects are sourced to.
    public var source: ActiveEffectSource {
        ActiveEffectSource(kind: .enchantment, record: enchantment)
    }

    /// Whether `keywords` satisfies the worn restriction: true when there is none,
    /// the list is empty, or the item has a listed keyword.
    /// - Parameter listedKeywords: the resolved `wornRestriction` list, or nil when
    ///   it could not be resolved, which allows everything.
    func allowsWearing(keywords: [FormID], listedKeywords: [FormID]?) -> Bool {
        guard let listedKeywords, !listedKeywords.isEmpty else { return true }
        let carried = Set(keywords.map(\.rawValue))
        return listedKeywords.contains { carried.contains($0.rawValue) }
    }
}

nonisolated extension ItemEnchantmentProfile {
    /// Resolves one carried item's enchantment, or nil when it has none or its
    /// `EITM` does not resolve.
    /// - Parameters:
    ///   - definition: the item view with the resolved enchantment and `EAMT` charge.
    ///   - store: the ENCH store with effects, cost, and the base chain.
    public static func resolve(
        _ definition: ItemDefinition,
        using store: EnchantmentStore
    ) -> ItemEnchantmentProfile? {
        guard
            let link = definition.enchantment,
            let resolvedID = link.resolvedID,
            let resolved = store.enchantment(resolvedID)
        else { return nil }
        var profile = ItemEnchantmentProfile(
            item: definition.formID,
            enchantment: ReferenceKey(resolved: resolved.id),
            parts: [ItemEnchantmentPart(
                plugin: resolved.sourcePlugin, entries: resolved.record.effects
            )],
            name: resolved.displayName,
            castingType: resolved.data?.castingType ?? .fireAndForget,
            delivery: resolved.data?.delivery ?? .touch,
            type: resolved.data?.type ?? .enchantment,
            capacity: Float(link.charge ?? 0),
            costPerUse: Float(resolved.cost.cost),
            wornRestriction: store.baseChain(of: resolved.id)
                .lazy
                .compactMap { $0.data?.wornRestrictions }
                .first
        )
        profile.destructionDamage = ObjectHealthDamage(of: resolved.effects)
        profile.extendsOnRecast = resolved.data?.flags.contains(.extendDurationOnRecast) ?? false
        if !resolved.cost.isManual {
            profile.effectCosts = resolved.effects.filter(\.countsTowardCost).map { effect in
                let skill = effect.effect?.effect.data?.magicSkill
                return ItemEnchantmentEffectCost(
                    cost: effect.cost,
                    skill: skill.flatMap { ActorValueIdentity.isSkill(index: $0) ? $0 : nil }
                )
            }
        }
        return profile
    }
}
