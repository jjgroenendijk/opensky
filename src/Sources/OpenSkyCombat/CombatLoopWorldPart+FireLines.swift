// The line of fire of a held arrow or a charged spell, in the loaded world.
// See docs/skyrim/combat/archery.md#the-line-of-fire.

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension CombatLoopWorldPart {
    struct FireLines {
        unowned let owner: CombatLoopWorldPart

        /// A shot that launches nothing has no path, so it is clear.
        func isClear(_ line: CombatFireLine) -> Bool {
            guard let launch = launch(of: line) else { return true }
            let shots = ArcheryShots(owner: owner)
            let aimsLow = !line.aimsNormally
                && owner.shared.archery?.settings
                .aimsLow(explosionRadius: launch.blastRadius, spellArea: 0) == true
            let origin = launch.origin + line.shift
            let point = shots.aimedPoint(
                at: line.target, by: line.shooter.key, aimsLow: aimsLow
            )
            let path = FirePath(
                from: origin,
                to: NPCArcheryAim.lead(
                    from: origin, to: point, velocity: line.targetVelocity,
                    speed: launch.profile.speed, gravity: launch.profile.aimGravity
                ),
                speed: launch.profile.speed,
                gravity: launch.profile.aimGravity,
                radius: launch.profile.collisionRadius,
                blastRadius: launch.blastRadius
            )
            return path.isClear(
                to: line.target, actors: bodies(besides: line.shooter.key), foes: line.foes,
                sweep: { owner.shared.world.movement.strikeSurface($0) }
            )
        }

        /// Where the shot of `line` meets its target.
        func aimPoint(of line: CombatFireLine) -> SIMD3<Float> {
            let shots = ArcheryShots(owner: owner)
            let point = shots.aimedPoint(at: line.target, by: line.shooter.key, aimsLow: false)
            guard let launch = launch(of: line) else { return point }
            return NPCArcheryAim.lead(
                from: launch.origin, to: point, velocity: line.targetVelocity,
                speed: launch.profile.speed, gravity: launch.profile.aimGravity
            )
        }

        func launchPoint(of line: CombatFireLine) -> SIMD3<Float> {
            launch(of: line)?.origin ?? line.shooter.feet
        }

        private func launch(of line: CombatFireLine) -> SpellLaunch? {
            let shooter = line.shooter
            switch line.weapon {
            case let .spell(spell):
                return owner.shared.world.spellLaunch(of: spell, by: shooter.key)
            case let .bow(bow):
                let shots = ArcheryShots(owner: owner)
                guard let arrow = shots.arrow(of: shooter.key, for: bow) else { return nil }
                return SpellLaunch(
                    origin: shots.launchOrigin(of: shooter, hand: bow.handType),
                    profile: arrow.profile, blastRadius: shots.blastRadius(of: arrow.profile)
                )
            }
        }

        /// Every standing body that can be in the way.
        private func bodies(besides shooter: ReferenceKey) -> [MeleeTarget] {
            let world = owner.shared.world
            var bodies = world.residentActors()
                .filter { !$0.isDead && $0.key != shooter }
                .map { MeleeTarget(key: $0.key, feet: $0.feet, capsule: $0.capsule) }
            if let player = world.playerAttacker {
                bodies.append(MeleeTarget(
                    key: player.key, feet: player.feet, capsule: player.capsule
                ))
            }
            return bodies
        }
    }
}
