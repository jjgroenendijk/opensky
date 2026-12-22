public import OpenSkyCombat

extension FakeCombatWorld {
    public func combatSweeps(_ blow: CombatBlow) -> Bool {
        sweepers.contains(blow.attacker)
    }
}
