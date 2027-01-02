// The magic of the NPC fighters over the session's port.

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension CombatLoopWorldPart {
    var combatMagic: any CombatMagicWorld {
        SessionMagic(owner: self)
    }

    struct SessionMagic: CombatMagicWorld {
        unowned let owner: CombatLoopWorldPart

        private var port: any CombatMagicPort {
            owner.shared.world.magic
        }

        func facts(of key: ReferenceKey, against target: ReferenceKey) -> CombatMagicFacts {
            CombatMagicItemReads(
                owner: owner, pair: CombatMagicPair(caster: key, target: target)
            ).facts()
        }

        func caster(of key: ReferenceKey) -> CombatCaster? {
            owner.shared.allowsActorCasting ? port.caster(of: key) : nil
        }

        func refreshed(
            _ item: CombatMagicItem, of key: ReferenceKey, against target: ReferenceKey
        ) -> CombatMagicItem {
            CombatMagicItemReads(
                owner: owner, pair: CombatMagicPair(caster: key, target: target)
            ).refreshed(item)
        }

        func isDark(for key: ReferenceKey) -> Bool {
            port.isDark(for: key)
        }

        func isInPlainBleedout(_ key: ReferenceKey) -> Bool {
            port.isInPlainBleedout(key)
        }

        func shoutAim(of key: ReferenceKey, with spell: ReferenceKey) -> CombatShoutAim {
            port.shoutAim(of: key, with: spell)
        }

        func canBeDisarmed(_ key: ReferenceKey) -> Bool {
            owner.shared.world.gearReads.equippedItems(of: key).contains { worn in
                owner.shared.items?.weapon(worn.item)
                    .map { !$0.flags.contains(.cannotDrop) } ?? false
            }
        }

        func heldRange(of key: ReferenceKey) -> Float? {
            CombatMagicItemReads(
                owner: owner, pair: CombatMagicPair(caster: key, target: key)
            ).heldRange()
        }

        func hasShotOnItsWay(to key: ReferenceKey) -> Bool {
            ShotThreats(owner: owner).isShotComing(at: key)
        }

        func aimPoint(of line: CombatFireLine) -> SIMD3<Float> {
            FireLines(owner: owner).aimPoint(of: line)
        }

        func launchPoint(of line: CombatFireLine) -> SIMD3<Float> {
            FireLines(owner: owner).launchPoint(of: line)
        }

        // MARK: - Calls

        func begin(in hand: SpellHand, dual: Bool, by key: ReferenceKey) -> Bool {
            port.begin(in: hand, dual: dual, by: key)
        }

        func release(in hand: SpellHand, by key: ReferenceKey) -> Bool {
            let leaves = port.release(in: hand, by: key)
            owner.shared.actorCastCount += leaves ? 1 : 0
            return leaves
        }

        func stop(in hand: SpellHand, by key: ReferenceKey, losesPayment: Bool) {
            port.stop(in: hand, by: key, losesPayment: losesPayment)
        }

        func shout(_ spell: ReferenceKey, by key: ReferenceKey) -> Bool {
            let starts = port.shout(spell, by: key)
            owner.shared.actorCastCount += starts ? 1 : 0
            return starts
        }

        func drink(_ item: FormID, by key: ReferenceKey) -> Bool {
            port.drink(item, by: key)
        }
    }
}
