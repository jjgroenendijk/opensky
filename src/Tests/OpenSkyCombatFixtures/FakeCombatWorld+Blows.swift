// The race attack, knockdown, and disease answers of `FakeCombatWorld`.

public import OpenSkyActorsInterface
public import OpenSkyCombat
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM

/// The race attack, knockdown, and disease reads a blow lands through.
extension FakeCombatWorld {
    /// The blow lands, and the fight hears of it as it does from the session's hit reports.
    @discardableResult
    public func applyCombatBlow(
        _ amount: Float, to key: ReferenceKey, blow: CombatBlow
    ) -> Bool {
        guard applyCombatDamage(amount, to: key) else { return false }
        fight?.noteHit(on: key, by: blow.attacker)
        return true
    }

    public func combatAttacks(of attacker: ReferenceKey) -> [RaceAttack] {
        raceAttacks[attacker] ?? []
    }

    public func combatAttackEvents(
        of key: ReferenceKey, right _: CombatHandType, left _: CombatHandType
    ) -> Set<String>? {
        clippedAttackEvents[key]
    }

    public func combatStamina(of key: ReferenceKey) -> Float? {
        staminas[key]
    }

    public func payCombatHitFrame(
        _ attack: NPCAttack, rightHand _: MeleeWeaponProfile, of key: ReferenceKey
    ) {
        paidHitFrames.append((key, attack.event))
    }

    public func knockDownCombatTarget(
        _ target: ReferenceKey, from _: SIMD3<Float>, magnitude: Float, staggerMult: Float
    ) {
        knockdowns.append((target, magnitude))
        knockdownStaggerMults.append(staggerMult)
    }

    public func combatAttackDisease(of attacker: ReferenceKey, event: String) -> ReferenceKey? {
        attackDiseases[attacker]?[event]
    }

    public func combatDiseaseResist(of target: ReferenceKey) -> Float? {
        diseaseResists[target]
    }

    @discardableResult
    public func contractCombatDisease(_ disease: ReferenceKey, on target: ReferenceKey) -> Bool {
        guard !contractedDiseases.contains(where: { $0 == (disease, target) }) else { return false }
        contractedDiseases.append((disease, target))
        return true
    }
}
