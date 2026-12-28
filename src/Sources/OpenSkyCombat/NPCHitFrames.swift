// The blows of an NPC whose behaviour graph plays the swing: one at each hit frame the
// graph fires. An NPC without a running graph lands its blow on the combat loop's timer.
// See docs/skyrim/combat/hit-frames.md.

import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPhysics

extension CombatLoopRuntime {
    /// `actor`'s graph took the start event of a swing or a bash.
    func startGraphSwing(of actor: ReferenceKey) {
        swings.graphSwings.insert(actor)
        updateBehavior(of: actor) { $0.graphStartedSwing() }
    }

    func dropGraphSwing(of actor: ReferenceKey) {
        guard swings.graphSwings.remove(actor) != nil else { return }
        updateBehavior(of: actor) { $0.graphEndedSwing() }
    }

    func hearSwing(_ event: String, from actor: ReferenceKey) {
        guard let world, swings.graphSwings.contains(actor) else { return }
        if let frame = HitFrameEvent(event) {
            updateBehavior(of: actor) { $0.graphStruck() }
            BehaviorStrikes(owner: self).land(frame, by: actor, world: world)
            return
        }
        switch event {
        case CombatGraphNames.attackWinStart, CombatGraphNames.attackWinStartLeft:
            // The next attack may start now, but later hit frames of this one still land.
            updateBehavior(of: actor) { $0.graphEndedSwing() }
        case CombatGraphNames.attackStop, CombatGraphNames.bashStop, CombatGraphNames.staggerStart:
            dropGraphSwing(of: actor)
        default:
            break
        }
    }
}

extension CombatLoopRuntime.BehaviorStrikes {
    fileprivate func land(
        _ frame: HitFrameEvent, by key: ReferenceKey, world: any CombatLoopWorld
    ) {
        guard
            let actor = world.combatActor(key: key), !actor.isDead,
            !world.combatInfluence(of: key).isEthereal,
            let target = owner.targets[key].flatMap({ meleeTarget($0, world: world) })
        else { return }
        payHitFrame(of: key, world: world)
        let strike = strike(of: frame, by: key, world: world)
        owner.swings.landingHand = strike.hand
        resolveContact(actor: actor, weapon: strike.weapon, target: target, world: world)
    }

    /// What one hit frame of the picked attack strikes with.
    func strike(
        of frame: HitFrameEvent, by key: ReferenceKey, world: any CombatLoopWorld
    ) -> HitFrameStrike {
        let right = world.combatWeapon(of: key)
        let attack = owner.swings.pickedAttacks[key]
        if attack?.isBash == true {
            return HitFrameStrike(right: right)
        }
        return HitFrameStrike(
            frame, attacksLeft: attack?.isLeftHand ?? (owner.strikes[key]?.hand == .left),
            right: right, left: world.combatLeftWeapon(of: key)
        )
    }

    /// Nil for a target that is no actor.
    func meleeTarget(_ key: ReferenceKey, world: any CombatLoopWorld) -> MeleeTarget? {
        let player = world.combatPlayer
        if key == player.key {
            return MeleeTarget(key: player.key, feet: player.feet, capsule: player.capsule)
        }
        return world.combatActor(key: key).map {
            MeleeTarget(key: $0.key, feet: $0.feet, capsule: $0.capsule)
        }
    }
}
