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
            actor.key != .player && !actor.isDead && FollowerDrawRule.draws(
                playerWeaponOut: true, isTeammate: world.combatIsTeammate(actor.key),
                distance: simd_distance(actor.feet, player),
                limit: owner.combatAI.teammateDrawDistance
            )
        }.map(\.key))
    }

    /// A follower with no weapon out takes its best one before it draws. The choice has no
    /// target, so no distance term counts; the held weapon wins a tie.
    func equipBestWeapon(of key: ReferenceKey, world: any CombatLoopWorld) {
        let style = owner.styleTuning(of: key) ?? .neutral
        let carried = world.combatCarriedWeapons(of: key)
        let held = carried.filter(\.isEquipped)
            .map { CombatWeaponChoice.baseScore($0, style: style) }.max() ?? 0
        let best = carried
            .map { (item: $0.item, score: CombatWeaponChoice.baseScore($0, style: style)) }
            .max { $0.score < $1.score }
        if let best, best.score > held {
            _ = world.equipCombatWeapon(best.item, on: key)
        }
    }
}

extension CombatLoopWorldPart {
    var combatPlayerWeaponOut: Bool {
        shared.melee?.isWeaponInHand ?? false
    }
}
