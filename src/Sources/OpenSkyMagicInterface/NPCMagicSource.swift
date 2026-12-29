// Something an NPC could cast or drink in a fight, with what it costs that NPC
// (docs/skyrim/combat/magic-choice.md).

public import OpenSkyFormatsESM
public import OpenSkyGameData

/// Where the effects come from.
nonisolated public enum NPCMagicOrigin: Equatable, Sendable {
    case spell
    case scroll(FormID)
    case staff(FormID)
    /// The shout, whose highest word with a spell counts.
    case shout(ReferenceKey)
    case potion(FormID)
}

nonisolated public struct NPCMagicSource: Sendable {
    public let origin: NPCMagicOrigin
    /// The spell, the scroll, the staff's enchantment, or the potion.
    public let key: ReferenceKey
    public let effects: [ResolvedSpellEffect]
    /// The hands its slot can take; nil for a voice or potion slot.
    public var hands: EquipSlotHandChoice?
    public var delivery = MagicEffectDelivery.selfTarget
    public var castingType = MagicEffectCastingType.fireAndForget
    public var chargeSeconds: Float = 0
    /// What one cast, or one second of a held one, costs this NPC.
    public var cost: Float = 0
    /// Nil has no limit.
    public var copies: Int?
    public var heldIn: Set<SpellHand> = []
    /// The projectile of its costliest effect that has one.
    public var projectile: FormID?
    /// Its effects count as poison, which the poison resistance holds back.
    public var isPoison = false
    /// The form ID in the load order, which decides between equal scores.
    public var order: UInt32 = 0

    public init(origin: NPCMagicOrigin, key: ReferenceKey, effects: [ResolvedSpellEffect]) {
        self.origin = origin
        self.key = key
        self.effects = effects
    }

    public init(origin: NPCMagicOrigin, spell: ResolvedSpell) {
        self.init(origin: origin, key: spell.key, effects: spell.effects)
        delivery = spell.data?.delivery ?? .selfTarget
        castingType = spell.data?.castingType ?? .fireAndForget
        chargeSeconds = spell.chargeSeconds
        projectile = spell.effects
            .filter { $0.effect?.effect.data?.projectile != nil }
            .max { $0.cost < $1.cost }?.effect?.effect.data?.projectile
    }

    /// The greatest skill level its effects ask for, by the skill's actor value.
    public var neededSkills: [Int32: Float] {
        effects.compactMap(\.effect?.effect.data).reduce(into: [:]) { needed, data in
            guard data.magicSkill >= 0 else { return }
            needed[data.magicSkill] = max(
                needed[data.magicSkill] ?? 0, Float(data.minimumSkillLevel)
            )
        }
    }
}
