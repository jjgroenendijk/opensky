// What one NPC fighter could hold, read from its inventory, its race, and its actor values
// (docs/skyrim/combat/equipment.md#which-items-it-lists).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyPhysics

struct CombatEquipmentReads {
    unowned let owner: CombatLoopWorldPart

    private struct Carrier {
        let key: ReferenceKey
        let rule: RaceWeaponRule
        let held: [FormID: CombatEquipmentSlots]
    }

    /// Weapons, shields, a torch in hand, and the bare hands. Bows count only with their
    /// arrows; an item kept for the player or barred by the race is left out.
    func facts(of key: ReferenceKey) -> CombatEquipmentFacts {
        guard let items = owner.shared.items else { return CombatEquipmentFacts() }
        let gear = owner.shared.world.gearReads
        let rule = gear.weaponRule(of: key)
        let carrier = Carrier(key: key, rule: rule, held: heldHands(of: key))
        var facts = CombatEquipmentFacts()
        var seen = Set<FormID>()
        for item in gear.carriedItems(of: key) where seen.insert(item).inserted {
            let hands = carrier.held[item] ?? []
            if let weapon = items.weapon(item) {
                if let made = carried(weapon, item: item, by: carrier) {
                    facts.weapons.append(made)
                }
            } else if let armor = items.armor[item.rawValue] {
                guard gear.equipment?.occupancy(of: item).hands.contains(.leftHand) == true
                else { continue }
                facts.shields.append(CombatCarriedShield(
                    item: item, armourRating: Float(armor.armorRating & 0xFFFF),
                    isEquipped: !hands.isEmpty
                ))
            } else if items.definition(item)?.family == .light {
                if hands.contains(.leftHand) {
                    facts.heldTorch = item
                } else if rule.allowed(.fixed(.leftHand)) != nil {
                    facts.carriedTorch = facts.carriedTorch ?? item
                }
            }
        }
        if let hands = rule.unarmed {
            facts.unarmed = unarmed(of: key)
            facts.unarmedSlots = CombatUnarmedSlots(hands)
        }
        facts.allowsMelee = rule.allowsMelee
        facts.dualWields = rule.dualWields
        facts.leftHandFirst = rule.leftHandFirst
        facts.blockSkill = value("Block", of: key)
        return facts
    }

    private func carried(
        _ weapon: Weapon, item: FormID, by carrier: Carrier
    ) -> CombatCarriedWeapon? {
        let key = carrier.key
        let gear = owner.shared.world.gearReads
        let profile = MeleeWeaponProfile(weapon: weapon)
        let occupied = gear.equipment?.occupancy(of: item).hands ?? .rightHand
        guard
            !weapon.moreFlags.contains(.playerOnly),
            carrier.rule.allows(type: weapon.animationType, hands: occupied)
        else { return nil }
        var made = CombatCarriedWeapon(
            item: item, profile: profile, flags: weapon.moreFlags, isEquipped: false,
            value: Int64(weapon.itemValue.value)
        )
        switch profile.handType {
        case .staff, .spell, .shield, .torch:
            return nil
        case .bow, .crossbow:
            let arrow = CombatCore.arrow(
                carried: gear.carriedItems(of: key), bolts: profile.handType == .crossbow,
                resolve: owner.shared.items?.archeryAmmunition ?? { _ in nil }
            )
            guard let arrow else { return nil }
            load(arrow, in: &made)
        default:
            made.damageBonus = value("Melee Damage", of: key)
        }
        made.heldIn = carrier.held[item] ?? []
        made.count = gear.itemCount(item, of: key)
        made.skillMultiplier = owner.shared.strikes.skillMultiplier(of: key, with: profile.handType)
        return made
    }

    /// What the arrow gives the bow that shoots it.
    private func load(_ arrow: ArcheryAmmunition, in bow: inout CombatCarriedWeapon) {
        bow.ballisticRange = NPCArcheryRange.ballisticRange(
            speed: arrow.profile.speed, gravity: arrow.profile.aimGravity
        )
        bow.blastRadius = owner.shared.explosions
            .spec(itemLink: arrow.profile.explosion)?.radius ?? 0
    }

    /// The weapon at `place` as `key` could use it. Nil for a staff, and for a weapon that its
    /// race cannot hold. A bow shoots the arrows that lie near it.
    func found(_ place: CombatWeaponPlace, by key: ReferenceKey) -> CombatCarriedWeapon? {
        let gear = owner.shared.world.gearReads
        guard
            let record = owner.shared.items?.weapon(place.item), record.animationType != .staff,
            !record.moreFlags.contains(.playerOnly),
            gear.weaponRule(of: key).allows(
                type: record.animationType,
                hands: gear.equipment?.occupancy(of: place.item).hands ?? .rightHand
            ),
            var made = weapon(place.item, of: key)
        else { return nil }
        if
            let arrows = place.arrows,
            let arrow = owner.shared.items?.archeryAmmunition(arrows.item)
        {
            load(arrow, in: &made)
        }
        return made
    }

    /// A weapon `key` does not carry, such as the one a bound weapon spell makes.
    func weapon(_ id: FormID, of key: ReferenceKey) -> CombatCarriedWeapon? {
        guard let weapon = owner.shared.items?.weapon(id) else { return nil }
        let profile = MeleeWeaponProfile(weapon: weapon)
        var made = CombatCarriedWeapon(
            item: id, profile: profile, flags: weapon.moreFlags, isEquipped: false
        )
        made.skillMultiplier = owner.shared.strikes.skillMultiplier(of: key, with: profile.handType)
        if !made.isRanged {
            made.damageBonus = value("Melee Damage", of: key)
        }
        return made
    }

    /// The default unarmed weapon with the actor's own bonus.
    private func unarmed(of key: ReferenceKey) -> CombatCarriedWeapon {
        let item = MeleeImpactChoice.defaultUnarmedWeapon
        let record = owner.shared.items?.weapon(item).map { MeleeWeaponProfile(weapon: $0) }
        var made = CombatCarriedWeapon(
            item: item,
            // No weapon record, so its reach is the race's.
            profile: record.map {
                MeleeWeaponProfile(damage: $0.damage, reach: $0.reach, speed: $0.speed)
            } ?? .unarmed,
            flags: [], isEquipped: false
        )
        made.damageBonus = value("Unarmed Damage", of: key)
        return made
    }

    private func value(_ name: String, of key: ReferenceKey) -> Float {
        ActorValueIdentity.index(named: name)
            .flatMap { owner.shared.world.actorValues(of: key)?($0) } ?? 0
    }

    /// The hands each worn item holds.
    private func heldHands(of key: ReferenceKey) -> [FormID: CombatEquipmentSlots] {
        let gear = owner.shared.world.gearReads
        let left = gear.leftHand(of: key)
        return gear.equippedItems(of: key).reduce(into: [:]) { held, worn in
            let fallback: HandSlots = owner.shared.items?.weapon(worn.item) == nil
                ? [] : .rightHand
            var hands = gear.equipment?.occupancy(of: worn.item).hands ?? fallback
            if let left, left.item == worn.item {
                hands = left.paired ? .bothHands : .leftHand
            }
            held[worn.item] = CombatEquipmentSlots(hands)
        }
    }
}

nonisolated extension CombatUnarmedSlots {
    init(_ choice: EquipSlotHandChoice) {
        switch choice {
        case let .fixed(hands): self = .fixed(CombatEquipmentSlots(hands))
        case let .choice(hands):
            let slots = CombatEquipmentSlots(hands)
            self = slots == .bothHands ? .eitherHand : .fixed(slots)
        }
    }
}

nonisolated extension CombatEquipmentSlots {
    init(_ hands: HandSlots) {
        self = []
        if hands.contains(.rightHand) {
            insert(.rightHand)
        }
        if hands.contains(.leftHand) {
            insert(.leftHand)
        }
    }
}
