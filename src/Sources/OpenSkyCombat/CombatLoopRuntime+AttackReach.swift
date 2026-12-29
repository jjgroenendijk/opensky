// The runtime's side of the reach check: the free way of a long attack, the combat area, and
// the line between both torsos. See docs/skyrim/combat/attack-reach.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

extension CombatLoopRuntime {
    /// Tests the attacks one fighter draws for one swing.
    struct AttackReach {
        let owner: CombatLoopRuntime
        let world: any CombatLoopWorld
        let actor: CombatActorObservation
        let target: MeleeTarget
        let clips: [String: AttackClipReach]
        let check: AttackReachCheck
        let weaponSpeed: Float
    }

    /// Where the living actors but `key` stand `seconds` from now.
    func bystanders(
        besides key: ReferenceKey, after seconds: Float, world: any CombatLoopWorld
    ) -> [ReferenceKey: CombatBystander] {
        let ahead = { (feet: SIMD3<Float>, key: ReferenceKey) in
            feet + (self.archers.targetTracks[key]?.velocity ?? .zero) * seconds
        }
        var others: [ReferenceKey: CombatBystander] = [:]
        for other in world.combatActors() where !other.isDead && other.key != key {
            others[other.key] = CombatBystander(
                place: ahead(other.feet, other.key), radius: other.capsule.radius * other.scale
            )
        }
        let player = world.combatPlayer
        others[player.key] = CombatBystander(
            place: ahead(player.feet, player.key), radius: player.capsule.radius * player.scale
        )
        return others
    }
}

extension CombatLoopRuntime.BehaviorInputReads {
    /// The reach check of a swing. Nil while the attack clips are not loaded.
    func attackReach(
        for swing: NPCSwing, bash: Bool,
        of fight: (actor: CombatActorObservation, target: MeleeTarget),
        world: any CombatLoopWorld
    ) -> CombatLoopRuntime.AttackReach? {
        let (actor, target) = fight
        let right = world.combatWeapon(of: actor.key)
        guard
            let clips = world.combatAttackClips(
                of: actor.key, right: right.handType, left: leftHand(of: actor.key, world: world)
            )
        else { return nil }
        let velocity = { (key: ReferenceKey) in
            owner.archers.targetTracks[key]?.velocity ?? .zero
        }
        let weapon = swing.weapons.first ?? right
        var check = AttackReachCheck(
            attacker: .init(
                feet: actor.feet, velocity: velocity(actor.key),
                height: actor.capsule.height * actor.scale
            ),
            target: .init(
                feet: target.feet, velocity: velocity(target.key), height: target.capsule.height
            ),
            heading: actor.yaw, scale: actor.scale,
            reach: bash ? bashReach(of: actor) : MeleeSwing.reach(
                weapon: weapon, settings: owner.settings, actorScale: actor.scale,
                unarmedReach: actor.unarmedReach
            ),
            radii: world.combatBodyRadius(of: actor.key) + world.combatBodyRadius(of: target.key)
        )
        check.targetIsPlayer = target.key == world.combatPlayer.key
        return CombatLoopRuntime.AttackReach(
            owner: owner, world: world, actor: actor, target: target, clips: clips, check: check,
            weaponSpeed: bash ? 1 : weapon.speed
        )
    }

    /// The animation type of the left hand. A shield counts as one.
    func leftHand(of actor: ReferenceKey, world: any CombatLoopWorld) -> CombatHandType {
        world.combatLeftWeapon(of: actor)?.handType
            ?? (world.combatWearsShield(actor) ? .shield : .handToHand)
    }
}

extension CombatLoopRuntime.AttackReach {
    func passes(_ attack: NPCAttack) -> Bool {
        guard
            let clip = clips[attack.event.lowercased()],
            var strike = check.strike(of: clip, weaponSpeed: weaponSpeed),
            owner.areaSphere(of: actor.key)?.holds(strike.end) != false
        else { return false }
        let others = owner.bystanders(
            besides: actor.key, after: strike.seconds, world: world
        )
        if let needed = strike.freeLength {
            let end = freeEnd(of: strike, others: Array(others.values))
            guard simd_distance(end, actor.feet) >= needed else { return false }
            strike.place = end
        }
        return check.reaches(strike, with: attack.data) && isOpen(strike, others: others)
    }

    /// Where a wall, an edge, or a body stops the attacker on its way.
    private func freeEnd(
        of strike: AttackReachCheck.Strike, others: [CombatBystander]
    ) -> SIMD3<Float> {
        let radius = actor.capsule.radius * actor.scale
        var end = strike.place
        switch world.combatStraightWay(from: actor.feet, to: end, radius: radius) {
        case .free: break
        case let .stopped(place): end = place
        case .refused: return actor.feet
        }
        return CombatStraightWalk.end(
            from: actor.feet, to: end, radius: radius, others: others
        )
    }

    /// Whether the line between both torsos meets nothing but the target.
    private func isOpen(
        _ strike: AttackReachCheck.Strike, others: [ReferenceKey: CombatBystander]
    ) -> Bool {
        let own = strike.place + SIMD3(0, 0, check.attacker.height / 2)
        let other = strike.targetPlace + SIMD3(0, 0, check.target.height / 2)
        let between = others.filter { key, body in
            key != target.key && abs(body.place.z - strike.place.z) < check.attacker.height
        }
        let stop = CombatStraightWalk.end(
            from: own, to: other, radius: 0, others: Array(between.values)
        )
        return stop == other && world.combatLineIsOpen(from: own, to: other)
    }
}
