// The body part a hit struck and what follows: a projectile damages the limb's actor
// value, and the part's blood impact sprays one decal on a nearby surface.
// See docs/skyrim/formats/body-parts.md#in-the-game.

import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRenderCore
import simd

extension CombatShared {
    /// One landed hit's body part effects.
    struct BodyPartHits {
        let shared: CombatShared

        /// AVIF index 24, Health.
        static let healthIndex: Int32 = 24

        /// The part a hit struck. A projectile's is on the body its contact point touches.
        /// Any other hit's is on the body closest to the attacker's weapon node, or to the
        /// contact point or the attacker's middle when its model has no such node.
        func struckPart(
            of target: ReferenceKey, by blow: (attacker: ReferenceKey?, hand: MeleeStrikeHand),
            kind: CombatHitKind, at point: SIMD3<Float>?
        ) -> StruckBodyPart? {
            guard kind != .other else { return nil }
            var aim = point
            if kind == .melee, let attacker = blow.attacker {
                let node = NPCLaunchNode.weapon(in: blow.hand)
                aim = shared.world.launchNodePoint(of: attacker, named: node) ?? point
                    ?? middle(of: attacker)
            }
            guard let aim else { return nil }
            return shared.world.struckBodyPart(of: target, closestTo: aim)
        }

        func land(
            _ hit: CombatHitRecord, on part: StruckBodyPart, target: ReferenceKey,
            at point: SIMD3<Float>?
        ) {
            damageLimb(hit, part: part, target: target)
            sprayBlood(
                hit, part: part, target: target,
                at: point ?? blowPoint(hit, on: target) ?? part.position
            )
        }

        private func damageLimb(
            _ hit: CombatHitRecord,
            part: StruckBodyPart,
            target: ReferenceKey
        ) {
            guard hit.kind == .ranged, let index = part.actorValue else { return }
            let world = shared.world
            var damage = BodyPartHitRules.limbDamage(
                hit.damage, part: part,
                baseHealth: world.baseActorValue(at: Self.healthIndex, of: target) ?? 0
            )
            if let attacker = hit.attacker {
                damage = shared.perks.limbDamage(damage, of: hit, by: attacker, on: target)
            }
            guard damage > 0 else { return }
            world.damageActorValue(at: index, by: damage, of: target)
        }

        /// The roll, then a ray from the hit point along the spray; the first world
        /// surface it meets takes the impact's decal.
        private func sprayBlood(
            _ hit: CombatHitRecord, part: StruckBodyPart, target: ReferenceKey,
            at point: SIMD3<Float>
        ) {
            let world = shared.world
            guard
                !hit.wasBlocked, let dataSet = part.bloodImpactDataSet,
                bodyBleeds(hit, target: target),
                world.bleeds(target, struckBy: hit.attacker),
                Float(shared.bloodRandom.percent()) < BodyPartHitRules.bloodSprayChance * 100,
                let source = hit.attacker.flatMap(middle(of:)) ?? hit.origin
            else { return }
            // A blow runs from middle to middle, a shot to where it touched.
            let away = (hit.kind == .melee ? middle(of: target) ?? point : point) - source
            let jitter = SIMD3(draw(), draw(), draw())
            guard
                let ray = BodyPartHitRules.bloodRay(hitDirection: away, jitter: jitter),
                let impact = shared.melee?.impacts?.impact(
                    dataSet: dataSet, material: world.impactMaterial(of: target)
                ),
                let surface = nearestSurface(from: point, along: ray)
            else { return }
            shared.pendingCommands.append(
                .placeBloodDecal(impact, at: surface.position, normal: surface.normal)
            )
        }

        /// The hit's own impact on the body leaves a particle or a decal.
        private func bodyBleeds(_ hit: CombatHitRecord, target: ReferenceKey) -> Bool {
            let world = shared.world
            let dataSet = MeleeImpactChoice.dataSet(
                weapon: (
                    hit.weapon,
                    hit.weapon.flatMap { shared.items?.weapon($0)?.impactDataSet }
                ),
                raceSet: hit.attacker.flatMap { world.unarmedImpactDataSet(of: $0) },
                blocked: false
            )
            return shared.melee?.impacts?.drawsBlood(
                dataSet: dataSet, material: world.impactMaterial(of: target)
            ) ?? false
        }

        /// The nearer of placed collision and the land along the spray, since the
        /// static sweep holds no terrain.
        private func nearestSurface(
            from point: SIMD3<Float>, along ray: SIMD3<Float>
        ) -> TerrainRayHit? {
            let reach = BodyPartHitRules.bloodSprayReach
            let swept = shared.world.movement.sweep(.sphere(
                center: point, radius: 1, direction: ray, maximumDistance: reach
            )).flatMap { hit in
                hit.startsOverlapping ? nil
                    : TerrainRayHit(
                        position: hit.position,
                        normal: hit.normal,
                        distance: hit.distance
                    )
            }
            let ground = shared.world.movement.groundHit(from: point, along: ray, within: reach)
            return [swept, ground].compactMap(\.self).min { $0.distance < $1.distance }
        }

        /// Where an NPC's blow bleeds; nil for another hit.
        private func blowPoint(
            _ hit: CombatHitRecord, on target: ReferenceKey
        ) -> SIMD3<Float>? {
            guard
                hit.kind == .melee, let attacker = hit.attacker.flatMap(middle(of:)),
                let target = middle(of: target)
            else { return nil }
            return BodyPartHitRules.blowPoint(target: target, attacker: attacker)
        }

        /// The middle of the body, from its capsule.
        private func middle(of key: ReferenceKey) -> SIMD3<Float>? {
            let body = key == .player
                ? shared.world.playerAttacker.map { ($0.feet, $0.capsule.height) }
                : shared.world.residentActor(key: key).map { ($0.feet, $0.capsule.height) }
            return body.map { $0 + SIMD3(0, 0, $1 / 2) }
        }

        /// One draw from -1 to 1.
        private func draw() -> Float {
            Float(shared.bloodRandom.percent()) / 49.5 - 1
        }
    }
}
