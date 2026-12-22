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
            // The archery tilt-up angle compensates for a bow's arrow drop, so it
            // applies to a bow's shot and to nothing else; a spell leaves straight
            // down the aim ray.
            let tilt = shot.usesArcheryTilt
                ? owner.settings.tiltUpAngle(firstPerson: shooter.isFirstPerson, bolt: shot.isBolt)
                .value
                : 0
            var direction = ProjectileFlight.aimDirection(
                cameraForward: shooter.aim, tiltDegrees: tilt
            )
            let pick = shooter.key == .player ? world.projectileAutoAim(from: shooter) : nil
            if shooter.key == .player {
                owner.lastAutoAim = pick
            }
            if let pick {
                direction = ProjectileAutoAim.turned(
                    direction, toward: pick.target.centre - shooter.origin,
                    atMost: ProjectileAutoAim.largestTurn(
                        spellWithFreeAim: shot.payload.arrow == nil && pick.rightHandIsFree,
                        firstPerson: shooter.isFirstPerson
                    )
                )
            }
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
            projectile.cause = shot.cause
            if shot.profile.kind == .beam {
                projectile.beamLength = beamLength(of: projectile)
            }
            projectile.firedInFirstPerson = shooter.key == .player && shooter.isFirstPerson
            if shooter.key == .player {
                owner.turnForKillCam(&projectile, shot: shot, aimTarget: pick?.target.key)
            }
            owner.nextID += 1
            owner.firedCount += 1
            owner.live.append(projectile)
            world.projectileLaunched(projectile)
            return projectile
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
                shooter: projectile.bouncedOff ?? projectile.shooter,
                sweep: { world.sweepProjectile($0) }
            )
        }
    }
}
