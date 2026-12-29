// The checks a held arrow and a charged spell pass before they leave.
// See docs/skyrim/combat/archery.md#the-line-of-fire and
// docs/skyrim/combat/npc-casting.md#aiming-a-spell.

import Foundation
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyPhysics

extension CombatLoopRuntime {
    /// Whether the spell `caster` lets go aims a large blast at the normal point, because
    /// its line of fire was blocked for too long.
    public func castAimsNormally(by caster: ReferenceKey) -> Bool {
        magics[caster]?.aimsNormally ?? false
    }

    /// The dead body that `caster` raises with the spell in its hand.
    public func corpseToRaise(by caster: ReferenceKey) -> ReferenceKey? {
        magics[caster]?.corpse
    }

    public func combatVelocity(of key: ReferenceKey) -> SIMD3<Float> {
        guard
            let track = archers.targetTracks[key],
            stepSeconds - track.step <= Double(Self.fixedStepSeconds) * 1.5
        else { return .zero }
        return track.velocity
    }

    /// The actors that the combat group of `key` fights: their targets and their attackers.
    /// The group is every fighter with the same target or the same commander.
    func groupTargets(of key: ReferenceKey) -> Set<ReferenceKey> {
        let fighters = targets.filter { machines[$0.key]?.isEngaged == true }
        let commander = commanders[key]
        var members = Set(fighters.filter { fighter in
            fighter.value == targets[key]
                || commander != nil && commanders[fighter.key] == commander
        }.keys)
        members.insert(key)
        if let commander {
            members.insert(commander)
        }
        var foes = Set(members.compactMap { targets[$0] })
        foes.formUnion(fighters.filter { members.contains($0.value) }.keys)
        if !playerListers.isDisjoint(with: members) {
            foes.insert(.player)
        }
        return foes
    }
}

extension CombatLoopRuntime.BehaviorStrikes {
    func fireLine(
        of actor: CombatActorObservation, at target: MeleeTarget, weapon: CombatFireLine.Weapon
    ) -> CombatFireLine {
        var line = CombatFireLine(
            shooter: actor, target: target,
            targetVelocity: owner.archers.targetTracks[target.key]?.velocity ?? .zero,
            weapon: weapon
        )
        line.foes = owner.groupTargets(of: actor.key)
        return line
    }
}
