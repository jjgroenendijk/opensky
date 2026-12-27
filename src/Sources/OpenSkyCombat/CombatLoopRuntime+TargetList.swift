// Whether the player is on a fighter's target list.
// See docs/skyrim/combat/loop.md#who-is-on-the-target-list.

import OpenSkyCombatInterface
public import OpenSkyFormatsESM

extension CombatLoopRuntime {
    /// The actor fights `target` from now on. A new target ends its move under way.
    func setTarget(_ target: ReferenceKey, of key: ReferenceKey) {
        let old = targets[key]
        guard old != target else { return }
        if old != nil {
            updateBehavior(of: key) { $0.changeTarget() }
        }
        targets[key] = target
    }

    /// The player joins the list by detection, a blow, a joined fight, or a direct start of
    /// combat, and stays on it while the fight lasts.
    func listsPlayer(
        _ key: ReferenceKey, player: ReferenceKey, world: any CombatLoopWorld
    ) -> Bool {
        if isSentAtPlayer(key) || world.combatAwareness(of: key, toward: player).isDetected {
            playerListers.insert(key)
        }
        return playerListers.contains(key)
    }

    /// Puts each actor that fights the player and that the player notices on the player's list.
    /// It stays there while it fights.
    func notePlayerTargets(world: any CombatLoopWorld) {
        var kept: [ReferenceKey] = []
        var isChanged = false
        for (key, box) in machines where box.isEngaged {
            let isListed = playerTargets.contains(key)
            guard isListed || targets[key] == .player && world.combatPlayerDetects(key)
            else { continue }
            isChanged = isChanged || !isListed
            kept.append(key)
        }
        if isChanged || kept.count != playerTargets.count {
            playerTargets = Set(kept)
        }
    }

    /// The target list of `key`: whom it fights, the player when it has noticed the player, and
    /// each foe or attacker that it has noticed.
    public func combatTargets(of key: ReferenceKey) -> Set<ReferenceKey> {
        guard key != .player else { return playerTargets }
        guard let world, machines[key]?.phase.isEngaged == true else { return [] }
        let foes = scannedFoes[key, default: []].map(\.target)
            + aggroFoePairs.filter { $0.observer == key }.map(\.target)
            + targets.filter { $0.value == key && machines[$0.key]?.phase.isEngaged == true }.keys
        var list = Set(foes.filter {
            world.combatAwareness(of: key, toward: $0).isDetected
        })
        list.insert(targets[key] ?? .player)
        if playerListers.contains(key) {
            list.insert(.player)
        }
        return list
    }

    /// Whether a fight without a target ends now. A running attack or stagger ends first.
    func mayEndFight(_ key: ReferenceKey) -> Bool {
        guard let phase = machines[key]?.phase else { return false }
        return phase.isEngaged && !phase.isAttacking && phase != .staggered
    }
}
