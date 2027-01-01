// What one actor's combat strength is made of: its hand weapons, readied spells, unarmed
// damage, armour, and health (docs/skyrim/combat/strength.md#one-actors-strength).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyProgressionInterface

extension CombatLoopWorldPart {
    func combatStrengthFacts(
        of key: ReferenceKey, best: CombatEquipmentItem?
    ) -> CombatStrengthFacts? {
        StrengthReads(owner: self).facts(of: key, best: best)
    }

    var combatArmourFactors: (scaling: Float, base: Float) {
        SharedCalls(owner: self).armourFactors
    }

    struct StrengthReads {
        unowned let owner: CombatLoopWorldPart

        func facts(of key: ReferenceKey, best: CombatEquipmentItem?) -> CombatStrengthFacts? {
            guard let health = owner.shared.world.health(of: key) else { return nil }
            let reads = ActorReads(owner: owner)
            let weapons = [reads.handWeapon(of: key, \.right), reads.handWeapon(of: key, \.left)]
                .compactMap(\.self).map { weaponFigure($0, of: key) }
            let spells = owner.shared.world.magic.magicSources(of: key, heldOnly: true)
                .map { spellFigure($0, of: key) }
            let values = owner.shared.world.actorValues(of: key)
            let (pieces, rating) = CombatShared.CombatArmor(shared: owner.shared)
                .wornRating(of: key)
            return CombatStrengthFacts(
                attackFigures: weapons + spells,
                unarmedDamage: values?(ActorValueIndex.unarmedDamage) ?? 0,
                inventoryBest: best.flatMap { figure(of: $0, of: key) },
                armourRating: rating,
                armourPieces: pieces.count { $0.type != .clothing },
                health: health.current
            )
        }

        /// The plain damage per second of one entry of the attack list.
        private func figure(of item: CombatEquipmentItem, of key: ReferenceKey) -> Float? {
            switch item {
            case let .weapon(weapon):
                CombatEquipmentReads(owner: owner).facts(of: key).weapons
                    .first { $0.item == weapon }.map { weaponFigure($0.profile, of: key) }
            case .unarmed:
                owner.shared.world.actorValues(of: key)?(ActorValueIndex.unarmedDamage)
            case .spell, .shout, .staff, .scroll:
                owner.shared.world.magic.magicSources(of: key, heldOnly: false)
                    .first { $0.equipmentItem == item }.map { spellFigure($0, of: key) }
            case .shield, .torch, .potion, .emptyHandBlock:
                nil
            }
        }

        private func weaponFigure(_ weapon: MeleeWeaponProfile, of key: ReferenceKey) -> Float {
            CombatStrength.weaponFigure(
                damage: weapon.temperedDamage,
                skillMultiplier: owner.shared.strikes
                    .skillMultiplier(of: key, with: weapon.handType),
                speed: weapon.speed,
                ranged: weapon.handType == .bow || weapon.handType == .crossbow
            )
        }

        /// An effect counts when its conditions pass on the caster.
        private func spellFigure(_ spell: NPCMagicSource, of key: ReferenceKey) -> Float {
            let magic = owner.shared.world.magic
            return CombatStrength.spellFigure(
                magnitudeSum: Self.healthDamage(
                    of: spell.effects.filter { magic.allows($0, on: key, by: key) }
                ),
                castSeconds: spell.chargeSeconds, divides: spell.castingType == .fireAndForget
            )
        }

        /// Counts detrimental effects on `Health`: the full magnitude when `Health` is the
        /// effect's value, times the weight when it is the second one.
        static func healthDamage(of effects: [ResolvedSpellEffect]) -> Float {
            let health = ActorValueIdentity.index(named: "Health")
            return effects.reduce(Float(0)) { sum, entry in
                guard
                    let data = entry.effect?.effect.data, data.flags.contains(.detrimental)
                else { return sum }
                let magnitude = max(entry.item.magnitude, 0)
                if data.relatedActorValue == health {
                    return sum + magnitude
                }
                return data.secondActorValue == health
                    ? sum + magnitude * data.secondActorValueWeight : sum
            }
        }
    }
}
