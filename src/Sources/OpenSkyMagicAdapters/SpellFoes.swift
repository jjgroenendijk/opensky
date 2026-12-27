// Whom the magic of a caster may hurt (docs/skyrim/magic/hazard-targets.md#whom-it-leaves-out).

import OpenSkyFactionsInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkySessionInterface

/// Asks the fights, the factions, and the packages who is whose foe.
@MainActor
public struct SpellFoes {
    private let combat: any CombatPort
    private let factions: any FactionPort
    private let packages: any PackagePort

    public init(
        combat: any CombatPort, factions: any FactionPort, packages: any PackagePort
    ) {
        self.combat = combat
        self.factions = factions
        self.packages = packages
    }

    /// Whether `actor` counts as hostile to `creator`, whose hazard it stands in.
    public func isHostile(_ actor: ReferenceKey, to creator: ReferenceKey) -> Bool {
        fights(actor, creator) || isAttacked(actor, by: creator)
            || factions.isHostile(actor, toward: creator)
    }

    /// Whether a hostile effect of `caster` works on `target`
    /// (docs/skyrim/magic/spell-delivery.md#who-may-be-harmed).
    func mayHarm(_ target: ReferenceKey, by caster: ReferenceKey) -> Bool {
        guard caster != .player, caster != target, let loop = combat.loop else { return true }
        let foes = loop.combatTargets(of: caster)
        return foes.isEmpty || foes.contains(target) || packages.ignoresCombat(caster)
    }

    /// An ally or a friend is no foe of an attacker, unless the attacker is Frenzied.
    private func isAttacked(_ actor: ReferenceKey, by creator: ReferenceKey) -> Bool {
        guard fights(creator, actor), !packages.ignoresCombat(creator) else { return false }
        guard let reaction = factions.reaction(of: actor, toward: creator), reaction <= .friend
        else { return true }
        return factions.profile(of: creator)?.aiData.aggression == .frenzied
    }

    private func fights(_ actor: ReferenceKey, _ foe: ReferenceKey) -> Bool {
        combat.loop?.combatTargets(of: actor).contains(foe) == true
    }
}
