// The line of fire of a held arrow or a charged spell, in the loaded world.
// See docs/skyrim/combat/npc-aim.md#the-line-of-fire.

import Foundation
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension CombatLoopWorldPart {
    /// Where a shot goes, without its noise and with it.
    struct FireLineAim {
        let origin: SIMD3<Float>
        let led: SIMD3<Float>
        let noisy: SIMD3<Float>
        let launch: SpellLaunch
    }

    struct FireLines {
        unowned let owner: CombatLoopWorldPart

        /// A shot that launches nothing has no path, so it is clear.
        func isClear(_ line: CombatFireLine) -> Bool {
            aim(of: line).map { isClear(line, to: $0) } ?? true
        }

        func test(_ line: CombatFireLine, within reach: Float) -> CombatShotTest {
            guard let aim = aim(of: line) else { return .clear(aim: nil) }
            guard simd_distance(aim.origin, aim.led) < reach else { return .outOfRange }
            return isClear(line, to: aim) ? .clear(aim: aim.noisy) : .blocked
        }

        private func isClear(_ line: CombatFireLine, to aim: FireLineAim) -> Bool {
            let (speed, gravity) = aim.launch.profile.aimFlight
            let path = FirePath(
                from: aim.origin, to: aim.noisy, speed: speed, gravity: gravity,
                radius: aim.launch.profile.collisionRadius, blastRadius: aim.launch.blastRadius,
                blastCentre: aim.led
            )
            return path.isClear(
                to: line.target, actors: bodies(besides: line.shooter.key), foes: line.foes,
                sweep: { owner.shared.world.movement.strikeSurface($0) }
            )
        }

        /// Nil for a shot that launches nothing.
        func aim(of line: CombatFireLine) -> FireLineAim? {
            guard let launch = launch(of: line) else { return nil }
            let aimsLow = !line.aimsNormally
                && owner.shared.archery?.settings
                .aimsLow(explosionRadius: launch.blastRadius, spellArea: 0) == true
            let feet = line.shooter.feet
            let (place, yaw) = stance(of: line, launch: launch)
            let origin = place + line.shift
                + Self.turned(launch.origin - feet, by: yaw - line.shooter.yaw)
            let point = ArcheryShots(owner: owner).aimedPoint(
                at: line.target, by: line.shooter.key, aimsLow: aimsLow
            )
            let led = lead(
                from: origin, to: point, at: line.target, with: launch.profile,
                releaseSeconds: line.releaseSeconds
            )
            let drifts = aimsLow || line.variance <= 0 ? [] : owner.shared.world
                .combatAimDrifts(at: line.target.key, by: line.shooter.key)
            let noisy = NPCArcheryAim.noisy(
                led, random: &owner.shared.archeryRandom, variance: line.variance, drifts: drifts
            )
            return FireLineAim(origin: origin, led: led, noisy: noisy, launch: launch)
        }

        /// Where the shot of `line` meets its target.
        func aimPoint(of line: CombatFireLine) -> SIMD3<Float> {
            var normal = line
            normal.aimsNormally = true
            normal.variance = 0
            return aim(of: normal)?.led ?? ArcheryShots(owner: owner)
                .aimedPoint(at: line.target, by: line.shooter.key, aimsLow: false)
        }

        /// The live lead of a spell that aims until it leaves, which has no noise.
        func aimPoint(of aim: NPCSpellAim, at key: ReferenceKey) -> SIMD3<Float>? {
            target(key).map {
                lead(
                    from: aim.origin, to: aim.point, at: $0, with: aim.profile,
                    releaseSeconds: aim.releaseSeconds
                )
            }
        }

        private func target(_ key: ReferenceKey) -> MeleeTarget? {
            let world = owner.shared.world
            guard key != .player else {
                return world.playerAttacker.map {
                    MeleeTarget(key: $0.key, feet: $0.feet, capsule: $0.capsule)
                }
            }
            return world.residentActor(key: key)
                .map { MeleeTarget(key: $0.key, feet: $0.feet, capsule: $0.capsule) }
        }

        private func lead(
            from origin: SIMD3<Float>, to point: SIMD3<Float>, at target: MeleeTarget,
            with profile: ProjectileProfile, releaseSeconds: Float = 0
        ) -> SIMD3<Float> {
            let (speed, gravity) = profile.aimFlight
            let shot = NPCArcheryAim.Shot(
                speed: speed, gravity: gravity, releaseSeconds: releaseSeconds
            )
            return NPCArcheryAim.combatLead(from: origin, to: point, shot: shot) { seconds in
                travel(of: target.key, from: target.feet, radius: target.radius, after: seconds)
            }
        }

        func facing(of line: CombatFireLine) -> CombatShotFacing {
            let (place, yaw) = stance(of: line, launch: launch(of: line))
            return CombatShotFacing(yaw: yaw, from: place, to: aimPoint(of: line))
        }

        /// Where the shooter stands and faces once the shot leaves: it moves on during the
        /// release, and turns toward its aim as fast as it can.
        private func stance(
            of line: CombatFireLine, launch: SpellLaunch?
        ) -> (feet: SIMD3<Float>, yaw: Float) {
            let (shooter, seconds) = (line.shooter, line.releaseSeconds)
            guard seconds > 0, let launch else { return (shooter.feet, shooter.yaw) }
            let place = shooter.feet + travel(
                of: shooter.key, from: shooter.feet,
                radius: shooter.capsule.radius * shooter.scale, after: seconds
            )
            let movement = owner.shared.world.movement
            if
                !movement.movesSideways(shooter.key),
                let yaw = motion(of: shooter.key).pathYaw(from: shooter.feet, after: seconds)
            {
                return (place, yaw)
            }
            let point = ArcheryShots(owner: owner)
                .aimedPoint(at: line.target, by: shooter.key, aimsLow: false)
            let aim = lead(
                from: launch.origin, to: point, at: line.target, with: launch.profile,
                releaseSeconds: seconds
            )
            let most = movement.turnSpeed(of: shooter.key) * seconds
            let way = CombatShotFacing(yaw: shooter.yaw, from: place, to: aim)
            let turn = remainder(way.toTarget - way.yaw, 2 * .pi)
            return (place, shooter.yaw + min(max(turn, -most), most))
        }

        private static func turned(_ offset: SIMD3<Float>, by angle: Float) -> SIMD3<Float> {
            SIMD3(
                offset.x * cos(angle) - offset.y * sin(angle),
                offset.x * sin(angle) + offset.y * cos(angle), offset.z
            )
        }

        /// How `key` moves now. The player counts with its mean speed.
        func motion(of key: ReferenceKey) -> TargetMotion {
            key == .player ? TargetMotion(velocity: owner.shared.playerTravel.velocity)
                : owner.shared.world.movement.targetMotion(of: key)
        }

        private func travel(
            of key: ReferenceKey, from feet: SIMD3<Float>, radius: Float, after seconds: Float
        ) -> SIMD3<Float> {
            guard seconds > 0 else { return .zero }
            let movement = owner.shared.world.movement
            return motion(of: key).place(from: feet, after: seconds) {
                movement.straightPlace(from: $0, to: $1, radius: radius)
            } - feet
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
