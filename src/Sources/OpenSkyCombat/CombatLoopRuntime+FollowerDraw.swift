// A follower draws its weapon with the player's and keeps it drawn while the player does
// (docs/skyrim/ai/follower-commands.md#drawn-weapon).

import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd

/// Which followers match the player's drawn weapon.
nonisolated enum FollowerDrawRule {
    static func draws(
        playerWeaponOut: Bool, isTeammate: Bool, distance: Float, limit: Float
    ) -> Bool {
        playerWeaponOut && isTeammate && distance < limit
    }
}

extension CombatLoopRuntime.WeaponReadiness {
    func followersMatchingPlayer(world: any CombatLoopWorld) -> Set<ReferenceKey> {
        guard world.combatPlayerWeaponOut else { return [] }
        let player = world.combatPlayer.feet
        return Set(world.combatActors().filter { actor in
            actor.key != .player && !actor.isDead && !world.combatUsesFurniture(actor.key)
                && FollowerDrawRule.draws(
                    playerWeaponOut: true, isTeammate: world.combatIsTeammate(actor.key),
                    distance: simd_distance(actor.feet, player),
                    limit: owner.combatAI.teammateDrawDistance
                )
        }.map(\.key))
    }

    /// A follower whose hands hold no weapon takes its best one before it draws. The choice
    /// has no target, so no distance counts; the higher gold value wins a tie.
    func equipBestWeapon(of key: ReferenceKey, world: any CombatLoopWorld) {
        let carried = world.combatCarriedWeapons(of: key)
        guard !carried.contains(where: \.isEquipped) else { return }
        let style = owner.styleTuning(of: key) ?? .neutral
        let best = carried
            .map { ($0, CombatWeaponChoice.baseScore($0, style: style)) }
            .max { ($0.1, $0.0.value) < ($1.1, $1.0.value) }
        if let (weapon, score) = best, score > 0 {
            _ = world.equipCombatWeapon(weapon.item, on: key)
        }
    }
}

extension CombatLoopWorldPart {
    var combatPlayerWeaponOut: Bool {
        shared.melee?.isWeaponInHand ?? false
    }
}
