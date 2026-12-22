// What other systems read of one fighter's machine. See docs/skyrim/combat/behavior.md.

public import OpenSkyActorsInterface
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM

extension CombatLoopRuntime {
    /// Where `key` is in a fight, or nil when it has no machine.
    public func phase(of key: ReferenceKey) -> CombatBehaviorPhase? {
        behaviors[key]?.phase
    }

    /// What `key`'s combat mind is doing, as the condition functions read it.
    /// A swing in progress carries its picked attack's type keyword.
    public func actionFacts(of key: ReferenceKey) -> ActorActionFacts? {
        guard var facts = behaviors[key].map(ActorActionFacts.init) else { return nil }
        if facts.attackState != .none {
            facts.attackType = swings.pickedAttacks[key]?.data.attackType
        }
        return facts
    }

    /// What `key` is blocking with, or nil when its guard is down. The answer
    /// `combatBlock(of:)` gives for every actor that is not the player.
    public func blockKind(of key: ReferenceKey) -> MeleeBlockKind? {
        behaviors[key]?.blockKind
    }
}
