// How a shot leaves its shooter, with auto-aim, and how one step finds what it hits.

import Foundation
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

extension ProjectileRuntime {
    struct Firing {
        let owner: ProjectileRuntime

        func fire(_ shot: ProjectileShot, from shooter: ProjectileShooter) -> LiveProjectile? {
            guard let world = owner.world, shot.profile.isFlyable else { return nil }
            if let ammunition = shot.consumedAmmunition, !world.consumeArrow(ammunition) {
                return nil
            }
            let isPlayer = shooter.key == .player
            let pick = isPlayer ? world.projectileAutoAim(from: shooter) : nil
            if isPlayer {
                owner.lastAutoAim = pick
            }
            let direction = isPlayer && shot.profile.kind != .lobber
                ? turned(shot, from: shooter, pick: pick, world: world)
                : plainDirection(shot, from: shooter)
            var projectile = LiveProjectile(
                id: owner.nextID,
                shooter: shooter.key,
                profile: shot.flightProfile,
                payload: paidPayload(of: shot, by: shooter.key, world: world),
                launchPosition: shooter.origin,
                launchDirection: direction,
                location: shooter.location,
                state: ProjectileFlight.launch(
                    from: shooter.origin,
                    along: direction,
                    profile: shot.flightProfile,
                    speedScale: shot.speedScale
                )
            )
            projectile.isBolt = shot.isBolt
            if shot.profile.kind == .beam {
                projectile.beamLength = beamLength(of: projectile)
            }
            projectile.firedInFirstPerson = isPlayer && shooter.isFirstPerson
            if isPlayer {
                owner.turnForKillCam(
                    &projectile, shot: shot,
                    line: tiltedLine(shot, from: shooter, firstPerson: true), aimTarget: pick?.key
                )
            }
            owner.nextID += 1
            owner.firedCount += 1
            owner.live.append(projectile)
            world.projectileLaunched(projectile)
            return projectile
        }

        /// The aim line raised by the angle of the shot's ammunition. A spell counts its turn
        /// from the line of an arrow (docs/skyrim/combat/assist.md#turning-the-projectile).
        private func tiltedLine(
            _ shot: ProjectileShot, from shooter: ProjectileShooter, firstPerson: Bool
        ) -> SIMD3<Float> {
            ProjectileFlight.aimDirection(
                cameraForward: shooter.aim,
                tiltDegrees: owner.settings.tiltUpAngle(
                    firstPerson: firstPerson, bolt: shot.isBolt
                ).value
            )
        }

        /// The launch direction of a shot with no aim point: only an arrow and a bolt tilt.
        private func plainDirection(
            _ shot: ProjectileShot, from shooter: ProjectileShooter
        ) -> SIMD3<Float> {
            guard shot.usesArcheryTilt else {
                return ProjectileFlight.aimDirection(cameraForward: shooter.aim, tiltDegrees: 0)
            }
            return tiltedLine(shot, from: shooter, firstPerson: shooter.isFirstPerson)
        }

        private func turned(
            _ shot: ProjectileShot, from shooter: ProjectileShooter,
            pick: ProjectileAimCandidate?, world: any ProjectileWorld
        ) -> SIMD3<Float> {
            guard let point = world.projectileAimPoint(from: shooter, pick: pick) else {
                return plainDirection(shot, from: shooter)
            }
            return ProjectileAutoAim.turned(
                tiltedLine(shot, from: shooter, firstPerson: shooter.isFirstPerson),
                toward: point - shooter.origin,
                atMost: ProjectileAutoAim.largestTurn(firstPerson: shooter.isFirstPerson)
            )
        }

        /// A bow pays its contact enchantment as the arrow leaves; without the charge the
        /// arrow flies plain (docs/skyrim/magic/item-enchantments.md#charge).
        private func paidPayload(
            of shot: ProjectileShot, by shooter: ReferenceKey, world: any ProjectileWorld
        ) -> ProjectilePayload {
            guard
                var arrow = shot.payload.arrow, let profile = arrow.enchantment,
                profile.isContact, !world.payWeaponEnchantment(profile, by: shooter)
            else { return shot.payload }
            arrow.enchantment = nil
            return .arrow(arrow)
        }

        /// One ray along the whole range: the hit point's distance, or the range on a miss.
        func beamLength(of projectile: LiveProjectile) -> Float {
            var reach = projectile
            reach.state.position = projectile.launchPosition
                + projectile.launchDirection * projectile.profile.range
            guard let hit = impact(of: reach, from: projectile.launchPosition) else {
                return projectile.profile.range
            }
            return simd_distance(projectile.launchPosition, hit.position)
        }

        func impact(
            of projectile: LiveProjectile,
            from previous: SIMD3<Float>
        ) -> ProjectileImpact? {
            guard let world = owner.world else { return nil }
            return ProjectileImpactQuery.first(
                step: ProjectileStep(
                    from: previous,
                    to: projectile.state.position,
                    radius: projectile.profile.collisionRadius
                ),
                targets: world.projectileTargets(),
                shooter: projectile.shooter,
                sweep: { world.sweepProjectile($0, meeting: projectile.profile.solidLayers) }
            )
        }
    }
}
