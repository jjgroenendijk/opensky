// The checks a held arrow and a charged spell pass before they leave.
// See docs/skyrim/combat/npc-aim.md#the-line-of-fire and
// docs/skyrim/combat/npc-casting.md#aiming-a-spell.

import Foundation
public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import simd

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

    /// Whether the group of `key` still notices `target`, so that a held shot may leave.
    func groupNotices(_ target: ReferenceKey, for key: ReferenceKey) -> Bool {
        guard let world, let group = groups.id(of: key) else { return true }
        return world.combatGroups.record(of: target, group: group).phase == .noticed
    }

    /// How fast the body of `key` moves now, for the plain lead of a shot.
    public func targetVelocity(of key: ReferenceKey) -> SIMD3<Float> {
        world?.combatTargetVelocity(of: key) ?? .zero
    }

    func combatVelocity(of key: ReferenceKey) -> SIMD3<Float> {
        guard
            let track = archers.targetTracks[key],
            stepSeconds - track.step <= Double(Self.fixedStepSeconds) * 1.5
        else { return .zero }
        return track.velocity
    }

    /// Where `aim` goes in a fight: the point its release was tested with, or the newest lead
    /// for a shout and a spell that keeps running. Nil outside a fight.
    public func castAimPoint(
        of aim: NPCSpellAim, at target: ReferenceKey, by caster: ReferenceKey
    ) -> SIMD3<Float>? {
        guard targets[caster] != nil else { return nil }
        let magic = magics[caster]
        if aim.isNoisy, magic?.shoutLoop.isShouting != true, let tested = magic?.aimPoint {
            return tested
        }
        var aim = aim
        aim.releaseSeconds = magic?.liveReleaseSeconds ?? 0
        return world?.combatAimPoint(of: aim, at: target)
    }
}

extension CombatLoopRuntime.BehaviorStrikes {
    func fireLine(
        of actor: CombatActorObservation, at target: MeleeTarget, weapon: CombatFireLine.Weapon
    ) -> CombatFireLine {
        var line = CombatFireLine(shooter: actor, target: target, weapon: weapon)
        line.foes = owner.combatTargets(of: actor.key)
        return line
    }
}
