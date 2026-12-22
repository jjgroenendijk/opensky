// Which actors the player's swing hits. See docs/skyrim/combat/melee.md, "Targets".

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

extension MeleeCombatRuntime {
    /// The reach the pick of a target uses on a mount, the program's default.
    static let mountedReach: Float = 135

    /// The actors this contact hits. A sweep attack hits every other actor in reach and in
    /// twice the cone first, in list order, and the main target last.
    func struckActors(world: any MeleeCombatWorld) -> [MeleeHit] {
        let sweeps = world.meleeSweeps(blow(world: world, weapon: strikeWeapon))
        guard sweeps || hitThisSwing.isEmpty else { return [] }
        let main = mainStrike(world: world)
        guard sweeps else { return main.map { [$0] } ?? [] }
        let cone = strikeCone(world: world)
        let others = world.meleeTargets().filter {
            $0.key != main?.target
                && cone.contains($0, widening: MeleeStrikeCone.wideCone)
        }
        return (others.map { cone.hit(on: $0) } + (main.map { [$0] } ?? []))
            .filter { !hitThisSwing.contains($0.target) }
    }

    /// The one actor a swing without a sweep hits: the smallest angle in the cone, else the
    /// first body a cast along the swing meets.
    func mainStrike(world: any MeleeCombatWorld) -> MeleeHit? {
        let targets = world.meleeTargets()
        let cone = strikeCone(world: world)
        let picked = cone.mainTarget(among: targets) { world.meleeHasClearLine(to: $0) }
        if let target = picked {
            return cone.hit(on: target)
        }
        return MeleeHitDetector.hits(
            swing: strikeVolume(of: world.meleeAttacker),
            targets: targets.filter { cone.isAhead($0) && world.meleeHasClearLine(to: $0) },
            attacker: world.meleeAttacker.key
        ).first
    }

    /// The swing as a moving capsule, for the cast and for objects.
    func strikeVolume(of attacker: MeleeAttacker) -> ShapeSweepQuery {
        MeleeSwing.volume(
            feet: attacker.feet, capsule: attacker.capsule, facing: attacker.facing,
            reach: strikeReach(of: attacker)
        )
    }

    private func strikeCone(world: any MeleeCombatWorld) -> MeleeStrikeCone {
        let attacker = world.meleeAttacker
        var body = MeleeTarget(key: attacker.key, feet: attacker.feet, capsule: attacker.capsule)
        body.bodyRadius = attacker.bodyRadius
        body.isSwimming = attacker.isSwimming
        return MeleeStrikeCone(
            attacker: body,
            heading: attacker.facing,
            attack: strikeAttack ?? RaceAttack.Properties(),
            reach: attacker.isMounted ? Self.mountedReach : strikeReach(of: attacker)
        )
    }
}
