// What one actor's combat strength is made of: its hand weapons, readied spells, unarmed
// damage, armour, and health (docs/skyrim/combat/strength.md#one-actors-strength).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyProgressionInterface

extension CombatLoopWorldPart {
    func combatStrengthFacts(of key: ReferenceKey) -> CombatStrengthFacts? {
        StrengthReads(owner: self).facts(of: key)
    }

    var combatArmourFactors: (scaling: Float, base: Float) {
        SharedCalls(owner: self).armourFactors
    }

    struct StrengthReads {
        unowned let owner: CombatLoopWorldPart

        func facts(of key: ReferenceKey) -> CombatStrengthFacts? {
            guard let health = owner.shared.world.health(of: key) else { return nil }
            let reads = ActorReads(owner: owner)
            let weapons = [reads.handWeapon(of: key, \.right), reads.handWeapon(of: key, \.left)]
                .compactMap(\.self).map { weaponFigure($0, of: key) }
            let spells = owner.shared.world.magic.magicSources(of: key, heldOnly: true)
                .map(spellFigure)
            let values = owner.shared.world.actorValues(of: key)
            let (pieces, rating) = CombatShared.CombatArmor(shared: owner.shared)
                .wornRating(of: key)
            return CombatStrengthFacts(
                attackFigures: weapons + spells,
                unarmedDamage: values?(ActorValueIndex.unarmedDamage) ?? 0,
                inventoryBest: key == .player ? nil : CombatEquipmentReads(owner: owner)
                    .facts(of: key).weapons.map { weaponFigure($0.profile, of: key) }.max(),
                armourRating: rating,
                armourPieces: pieces.count { $0.type != .clothing },
                health: health.current
            )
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

        private func spellFigure(_ spell: NPCMagicSource) -> Float {
            CombatStrength.spellFigure(
                magnitudeSum: Self.healthDamage(of: spell.effects),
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
