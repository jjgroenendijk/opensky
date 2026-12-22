// Which actors one melee swing hits: a heading cone from the attack data and a reach
// between the two bodies. See docs/skyrim/combat/attack-data.md, "The hit cone".

import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

nonisolated struct MeleeStrikeCone: Sendable {
    /// Feet this far apart make a fighter measure its own combat target flat.
    static let flatFeetDifference: Float = 48
    /// A dead target, and every extra target of a sweep attack, doubles the cone.
    static let wideCone: Float = 2

    /// The attacker as a body.
    let attacker: MeleeTarget
    /// Its yaw in radians.
    let heading: Float
    let attack: RaceAttack.Properties
    let reach: Float

    /// Whether `target` is in reach and in the cone. `isCombatTarget` marks a fighter's
    /// test against the actor it fights.
    func contains(
        _ target: MeleeTarget, widening: Float = 1, isCombatTarget: Bool = false
    ) -> Bool {
        guard target.key != attacker.key, gap(to: target, isCombatTarget: isCombatTarget) <= reach
        else { return false }
        return NPCAttackPick.isInCone(
            attack, heading: heading, directionToTarget: direction(to: target),
            mult: widening * (target.isDead ? Self.wideCone : 1)
        )
    }

    /// The target in the cone with the smallest angle from the heading, not the nearest.
    func mainTarget(
        among targets: [MeleeTarget], hasClearLine: (MeleeTarget) -> Bool
    ) -> MeleeTarget? {
        targets
            .filter { contains($0) && hasClearLine($0) }
            .min { (angle(to: $0), $0.key) < (angle(to: $1), $1.key) }
    }

    /// The blow on `target`: the point of its body that faces the attacker's middle.
    func hit(on target: MeleeTarget) -> MeleeHit {
        let segment = target.segment
        let middle = attacker.centre
        let height = min(max(middle.z, segment.first.z), segment.second.z)
        let yaw = direction(to: target)
        let toward = SIMD3(cosf(yaw), sinf(yaw), 0)
        return MeleeHit(
            target: target.key,
            distance: max(0, gap(to: target, isCombatTarget: false)),
            position: SIMD3(target.feet.x, target.feet.y, height) - toward * target.radius
        )
    }

    /// Whether `target` stands in front of the attacker, where a cast along the swing goes.
    func isAhead(_ target: MeleeTarget) -> Bool {
        angle(to: target) < .pi / 2
    }

    /// From centre to centre, less both radii. Two swimmers are measured flat.
    private func gap(to target: MeleeTarget, isCombatTarget: Bool) -> Float {
        var offset = target.centre - attacker.centre
        let overlaps = target.feet.z <= attacker.feet.z + attacker.capsule.height
            && attacker.feet.z <= target.feet.z + target.capsule.height
        let feetDifference = abs(target.feet.z - attacker.feet.z)
        let bothSwim = attacker.isSwimming && target.isSwimming
        if overlaps, bothSwim || (isCombatTarget && feetDifference >= Self.flatFeetDifference) {
            offset.z = 0
        }
        return simd_length(offset) - attacker.radius - target.radius
    }

    private func direction(to target: MeleeTarget) -> Float {
        let offset = target.feet - attacker.feet
        guard offset.x != 0 || offset.y != 0 else { return heading }
        return atan2f(offset.y, offset.x)
    }

    private func angle(to target: MeleeTarget) -> Float {
        abs(remainder(direction(to: target) - heading, 2 * .pi))
    }
}
