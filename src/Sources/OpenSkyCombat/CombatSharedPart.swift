// The calls every combat world forwards to the world's reporter and the player's
// behavior graph.

import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyProgressionInterface
import OpenSkyWorldState
import simd

/// The base of the combat world parts. The reporting and graph calls a runtime makes
/// go to the world.
class CombatSharedPart {
    let shared: CombatShared

    init(shared: CombatShared) {
        self.shared = shared
    }

    @discardableResult
    func reportScriptHit(_ hit: ScriptHitEvent) -> Int {
        shared.world.reporter.reportScriptHit(hit)
    }

    @discardableResult
    func reportSkillUse(_ use: SkillUseEvent) -> Float {
        shared.world.reporter.reportSkillUse(use)
    }

    func touchRunes(_ touch: RuneTouch) {
        shared.world.reporter.touchRunes(touch)
    }

    @discardableResult
    func applySpellHit(_ hit: SpellHit) -> SpellHitReport {
        shared.world.reporter.applySpellHit(hit)
    }

    @discardableResult
    func applyWeaponEnchantment(_ hit: WeaponEnchantmentHit) -> WeaponEnchantmentReport? {
        shared.world.reporter.applyWeaponEnchantment(hit)
    }

    func payWeaponEnchantment(
        _ profile: ItemEnchantmentProfile, by attacker: ReferenceKey
    ) -> Bool {
        shared.world.reporter.payWeaponEnchantment(profile, by: attacker)
    }

    func applyWeaponPoison(_ hit: WeaponPoisonHit) {
        shared.world.reporter.applyWeaponPoison(hit)
    }

    @discardableResult
    func applyWeaponEnhancement(attacker: ReferenceKey, target: ReferenceKey) -> Int {
        shared.world.reporter.applyWeaponEnhancement(attacker: attacker, target: target)
    }

    func spellLanded(_ payload: SpellPayload, at point: SIMD3<Float>) {
        shared.world.reporter.spellLanded(payload, at: point)
    }

    /// Only the player carries a behavior graph, so an event on an NPC
    /// answers false.
    @discardableResult
    func raiseCombatEvent(_ name: String, on target: ReferenceKey?) -> Bool {
        guard
            let target,
            target != .player else { return raiseOnPlayer(name) }
        return shared.world.movement.raiseActorGraphEvent(name, on: target)
    }

    private func raiseOnPlayer(_ name: String) -> Bool {
        let isAccepted = shared.world.movement.raisePlayerGraphEvent(name)
        if
            isAccepted,
            [CombatGraphNames.recoilStart, CombatGraphNames.recoilLargeStart].contains(name)
        {
            shared.melee?.beginRecoil(with: name)
        }
        return isAccepted
    }

    /// What `actor`'s graph, the player's included, did with the equip or unequip `event`.
    /// Without an event no idle passed, which counts as a refusal.
    func drawClip(
        after event: String?, isSheathing: Bool, of actor: ReferenceKey
    ) -> WeaponDrawClip {
        let graph = shared.world.movement
        return CombatGraphNames.drawClip(
            isSheathing: isSheathing,
            isTaken: event.map { graph.actorGraphHandled($0, on: actor) } ?? false,
            flag: { graph.actorGraphVariable(named: $0, on: actor)?.boolValue }
        )
    }

    func writeCombatVariable(_ value: BehaviorVariableValue, named name: String) {
        shared.world.movement.writePlayerGraphVariable(value, named: name)
    }

    func writeCombatVariable(
        _ value: BehaviorVariableValue, named name: String, on target: ReferenceKey?
    ) {
        guard let target, target != .player else {
            shared.world.movement.writePlayerGraphVariable(value, named: name)
            return
        }
        shared.world.movement.writeActorGraphVariable(value, named: name, on: target)
    }

    func impactMaterial(of target: ReferenceKey) -> FormID? {
        shared.world.impactMaterial(of: target)
    }

    func unarmedImpactDataSet(of attacker: ReferenceKey) -> FormID? {
        shared.world.unarmedImpactDataSet(of: attacker)
    }
}
