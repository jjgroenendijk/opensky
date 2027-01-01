// An NPC archer's shot: its own bow and arrow, aimed by the game's NPC rules (lead,
// tracker noise, spread). See docs/skyrim/combat/archery.md, NPC archers.

import OpenSkyActorsInterface
public import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
import simd

/// One NPC shot: who shoots, at what, with which bow.
nonisolated public struct CombatArrowShot: Equatable, Sendable {
    public let shooter: CombatActorObservation
    public let target: MeleeTarget
    public let bow: MeleeWeaponProfile
    /// What a UseWeapon package changes about the shot.
    public var options: WeaponUseOptions = []
    /// The line of fire was blocked for too long, so a large blast aims at the normal point.
    public var aimsNormally = false
    /// Where the test before the release aimed, which the shot copies.
    public var testedAim: SIMD3<Float>?
    /// A shot of a package outside a fight has a plain lead and no noise.
    public var isInFight = true
    /// Where a target that is no actor is aimed at.
    public var aim: SIMD3<Float>?

    public init(
        shooter: CombatActorObservation, target: MeleeTarget, bow: MeleeWeaponProfile
    ) {
        self.shooter = shooter
        self.target = target
        self.bow = bow
    }
}

extension CombatLoopWorldPart {
    /// False when the shooter carries no arrow or the session has no archery.
    func fireCombatArrow(_ shot: CombatArrowShot) -> Bool {
        ArcheryShots(owner: self).fireCombatArrow(shot)
    }

    func endPackageShots(by shooter: ReferenceKey) {
        shared.archery?.projectiles.endPackageShots(by: shooter)
    }

    func combatLineIsClear(_ line: CombatFireLine) -> Bool {
        FireLines(owner: self).isClear(line)
    }

    func combatShotFacing(_ line: CombatFireLine) -> CombatShotFacing {
        FireLines(owner: self).facing(of: line)
    }

    func testCombatShot(_ line: CombatFireLine, within reach: Float) -> CombatShotTest {
        FireLines(owner: self).test(line, within: reach)
    }

    func combatGraphSeconds(
        until mark: String, after event: String, on key: ReferenceKey
    ) -> Float? {
        shared.world.movement.graphSeconds(until: mark, after: event, on: key)
    }

    func noteCombatStep(_ seconds: Float) {
        shared.playerTravel.note(
            shared.world.movement.targetMotion(of: .player).velocity, after: seconds
        )
    }

    func combatTargetVelocity(of key: ReferenceKey) -> SIMD3<Float> {
        FireLines(owner: self).motion(of: key).velocity
    }

    func combatAimPoint(of aim: NPCSpellAim, at target: ReferenceKey) -> SIMD3<Float>? {
        FireLines(owner: self).aimPoint(of: aim, at: target)
    }

    func combatAimPoint(
        of shooter: CombatActorObservation, at point: SIMD3<Float>, velocity: SIMD3<Float>
    ) -> SIMD3<Float>? {
        ArcheryShots(owner: self).aimPoint(of: shooter, at: point, velocity: velocity)
    }

    /// The shooter's Archery skill, or the starting value without actor values.
    private func archerySkill(of key: ReferenceKey) -> Float {
        ArcheryShots(owner: self).archerySkill(of: key)
    }
}

extension CombatLoopWorldPart {
    /// Fires the arrows of NPC archers and reads their archery skill.
    struct ArcheryShots {
        unowned let owner: CombatLoopWorldPart

        func aimPoint(
            of shooter: CombatActorObservation, at point: SIMD3<Float>, velocity: SIMD3<Float>
        ) -> SIMD3<Float>? {
            let bow = owner.combatWeapon(of: shooter.key)
            guard let arrow = arrow(of: shooter.key, for: bow) else { return nil }
            let origin = launchOrigin(of: shooter, hand: bow.handType)
            return NPCArcheryAim.plainLead(
                from: origin, to: point, velocity: velocity, speed: arrow.profile.speed,
                gravity: arrow.profile.aimGravity
            )
        }

        /// The aim line before the spread: along the arc to the tested aim point of a fighter,
        /// or to the plain lead of a package. Straight at the target when the `PROJ` turns
        /// combat aim correction off.
        private func launch(
            _ shot: CombatArrowShot, from origin: SIMD3<Float>, with profile: ProjectileProfile
        ) -> SIMD3<Float> {
            let aimsLow = shot.isInFight && !shot.aimsNormally && owner.shared.archery?.settings
                .aimsLow(explosionRadius: blastRadius(of: profile), spellArea: 0) == true
            let centre = aimedPoint(of: shot, aimsLow: aimsLow)
            func straight(to point: SIMD3<Float>) -> SIMD3<Float> {
                NPCArcheryAim.ballistic(from: origin, to: point, speed: 0, gravity: 0)
            }
            guard profile.correctsCombatAim else { return straight(to: centre) }
            guard shot.isInFight else {
                return straight(to: NPCArcheryAim.plainLead(
                    from: origin, to: centre,
                    velocity: owner.combatTargetVelocity(of: shot.target.key),
                    speed: profile.speed, gravity: profile.aimGravity
                ))
            }
            var line = CombatFireLine(
                shooter: shot.shooter, target: shot.target, weapon: .bow(shot.bow)
            )
            line.aimsNormally = shot.aimsNormally
            line.variance = NPCArcheryAim.aimVariance
            return NPCArcheryAim.ballistic(
                from: origin,
                to: shot.testedAim ?? FireLines(owner: owner).aim(of: line)?.noisy ?? centre,
                speed: profile.speed, gravity: profile.aimGravity
            )
        }

        /// The point the shot aims at before the lead. The middle of the capsule stands in
        /// for a target without body points.
        func aimedPoint(of shot: CombatArrowShot, aimsLow: Bool) -> SIMD3<Float> {
            shot.aim ?? aimedPoint(at: shot.target, by: shot.shooter.key, aimsLow: aimsLow)
        }

        func aimedPoint(
            at target: MeleeTarget, by shooter: ReferenceKey, aimsLow: Bool
        ) -> SIMD3<Float> {
            owner.shared.world.combatAimPoint(at: target.key, by: shooter, aimsLow: aimsLow)
                ?? target.feet + SIMD3(0, 0, target.capsule.centreHeight)
        }

        /// Zero for an arrow without an explosion.
        func blastRadius(of profile: ProjectileProfile) -> Float {
            owner.shared.explosions.spec(itemLink: profile.explosion)?.radius ?? 0
        }

        /// The arrow or bolt that `key` shoots next from `bow`.
        func arrow(of key: ReferenceKey, for bow: MeleeWeaponProfile) -> ArcheryAmmunition? {
            let gear = owner.shared.world.gearReads
            guard let items = owner.shared.items else { return nil }
            return CombatCore.arrow(
                equipped: gear.equippedItems(of: key).map(\.item),
                carried: gear.carriedItems(of: key),
                bolts: bow.handType == .crossbow,
                resolve: items.archeryAmmunition
            )
        }

        func fireCombatArrow(_ shot: CombatArrowShot) -> Bool {
            let key = shot.shooter.key
            let gear = owner.shared.world.gearReads
            guard
                let archery = owner.shared.archery, let arrow = arrow(of: key, for: shot.bow),
                arrow.profile.isFlyable else { return false }
            if spendsArrows(key, with: shot.bow), !gear.removeOne(arrow.item, from: key) {
                return false
            }
            let origin = launchOrigin(of: shot.shooter, hand: shot.bow.handType)
            let launch = launch(shot, from: origin, with: arrow.profile)
            let alwaysHits = shot.options.contains(.alwaysHits)
            let maximum = alwaysHits ? 0 : NPCArcheryAim.maximumSpread(
                skill: owner.archerySkill(of: key), coneDegrees: archery.settings.npcSpreadDegrees
            )
            let direction = NPCArcheryAim.spread(
                launch, maximum: maximum, random: &owner.shared.archeryRandom
            )
            var payload = ArrowPayload(
                damage: ArcheryDamage.resolve(
                    bowDamage: shot.bow.damage, arrowDamage: arrow.damage,
                    tempering: shot.bow.tempering,
                    weaponMult: owner.shared.weaponDamage.weaponMult,
                    skillMultiplier: owner.shared.strikes
                        .skillMultiplier(of: key, with: shot.bow.handType)
                ),
                weapon: shot.bow.weapon,
                ammunition: arrow.item
            )
            payload.spendsAmmunition = false
            payload.options = shot.options
            payload.certainTarget = alwaysHits ? shot.target.key : nil
            payload.stagger = shot.bow.stagger
            payload.handType = shot.bow.handType
            var fired = ProjectileShot(profile: arrow.profile, payload: .arrow(payload))
            fired.tiltsUp = false
            let shooter = ProjectileShooter(
                key: key, origin: origin, aim: direction, isFirstPerson: false,
                location: owner.shared.world.movement.cellLocation(of: key)
            )
            return archery.projectiles.fire(fired, from: shooter) != nil
        }

        /// Only a teammate with a playable bow, and a weapon with the flag, use up arrows
        /// (docs/skyrim/combat/archery.md#ammunition).
        func spendsArrows(_ shooter: ReferenceKey, with bow: MeleeWeaponProfile) -> Bool {
            guard let weapon = bow.weapon.flatMap({ owner.shared.items?.weapon($0) })
            else { return false }
            return weapon.moreFlags.contains(.npcsUseAmmo)
                || !weapon.flags.contains(.nonPlayable) && owner.combatIsTeammate(shooter)
        }

        /// The shooter's launch node, or 96 units above its feet without one.
        func launchOrigin(
            of shooter: CombatActorObservation, hand: CombatHandType
        ) -> SIMD3<Float> {
            NPCLaunchNode.origin(
                node: owner.shared.world.launchNodePoint(
                    of: shooter.key, named: NPCLaunchNode.name(for: hand)
                ),
                feet: shooter.feet
            )
        }

        func archerySkill(of key: ReferenceKey) -> Float {
            guard
                let index = ActorValueIdentity.index(named: "Archery"),
                let skill = owner.shared.world.actorValues(of: key)?(index)
            else { return ArcheryDamage.defaultArcherySkill }
            return skill
        }
    }
}
