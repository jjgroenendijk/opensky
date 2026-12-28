// What a landed projectile does, by payload: an arrow's damage, riders, and skill uses,
// a spell's effect list, the impact chain, the push on a loose body, and the explosion.
// See docs/skyrim/combat/projectiles.md, docs/skyrim/magic/spell-delivery.md, and
// docs/skyrim/formats/explosions.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyProgressionInterface
import simd

/// Part of `ProjectileRuntime`: one landed projectile's effects on the world.
@MainActor
struct ProjectilePayloadLanding {
    /// Nil in a session without one: the push and the explosion still happen.
    let world: (any ProjectileWorld)?
    let areaSettings: MagicAreaSettings
    let impacts: MeleeImpactResolver?
    let explosions: ExplosionRuntime?

    /// What the runtime records of one landing.
    struct Report {
        /// What an arrow did to the actor it struck.
        let blow: ArrowBlowResult?
        let spellHit: SpellHitReport?
        /// An arrow that struck an actor, which may keep it.
        let keptArrow: (arrow: ArrowPayload, target: ReferenceKey)?
        /// The struck `IPCT`'s result: 1 destroy, 2 bounce, 3 impale, 4 stick; 0 or nil
        /// leaves it to the default rule (docs/skyrim/formats/footstep.md).
        var impactResult: UInt8?

        var appliedDamage: Float {
            blow.map { $0.landed ? $0.damage.applied : 0 } ?? 0
        }

        /// The impact destroys the projectile, so it neither bounces nor sticks.
        var destroys: Bool {
            impactResult == 1
        }
    }

    func land(_ projectile: LiveProjectile, impact: ProjectileImpact) -> Report {
        let arrow = applyArrow(projectile, impact: impact)
        let spellHit = applySpell(projectile, impact: impact)
        blameCause(of: projectile, impact: impact)
        let isBlocked = arrow.blow?.damage.wasBlocked ?? false
        let result = impactResult(of: impact, projectile: projectile, isBlocked: isBlocked)
        playImpact(of: impact, projectile: projectile, isBlocked: isBlocked)
        ProjectileBodyPush(explosions: explosions).pushStruckBody(projectile, impact: impact)
        damageStruckObject(projectile, impact: impact)
        detonateExplosion(of: projectile, impact: impact)
        return Report(
            blow: arrow.blow, spellHit: spellHit, keptArrow: arrow.kept,
            impactResult: result
        )
    }

    /// The result byte of the `IPCT` this hit plays.
    private func impactResult(
        of impact: ProjectileImpact, projectile: LiveProjectile, isBlocked: Bool
    ) -> UInt8? {
        guard let world, let impacts else { return nil }
        let payload = projectile.payload
        let material = material(of: impact, isBlocked: isBlocked, world: world)
        let dataSet = payload.spell?.launchedImpactDataSet ?? payload.arrow?.impactDataSet
        return dataSet.flatMap { impacts.impact(dataSet: $0, material: material)?.effect?.result }
    }

    /// The surface's own, else the shield's for a blocked arrow, else the race's.
    private func material(
        of impact: ProjectileImpact, isBlocked: Bool, world: any ProjectileWorld
    ) -> FormID? {
        impact.material ?? impact.target.flatMap { target in
            (isBlocked ? world.shieldBlockMaterial(of: target) : nil)
                ?? world.impactMaterial(of: target)
        }
    }

    // MARK: - Private

    /// What one landed arrow did to an actor; nothing for any other landing.
    private func applyArrow(
        _ projectile: LiveProjectile, impact: ProjectileImpact
    ) -> (blow: ArrowBlowResult?, kept: (ArrowPayload, ReferenceKey)?) {
        guard
            let arrow = projectile.payload.arrow, !arrow.options.contains(.dealsNoDamage),
            let target = impact.target ?? arrow.certainTarget, let world
        else { return (nil, nil) }
        // Read before the damage: the hit itself makes the target aware.
        let sneak = world.projectileIsSneakAttack(by: projectile.shooter, on: target)
        var blow = ArrowBlow(
            arrow.damage.applied, to: target, from: projectile.shooter, at: impact.position
        )
        blow.shield = impact.shield
        let result = world.landArrow(blow)
        guard result.landed else { return (result, nil) }
        // After the damage, as the melee path does.
        var event = ScriptHitEvent(
            target: target,
            aggressor: projectile.shooter,
            source: arrow.weapon,
            projectile: projectile.profile.projectile,
            isSneakAttack: sneak,
            isBlocked: result.damage.wasBlocked,
            damage: result.damage.applied
        )
        event.startsNoFight = arrow.options.contains(.startsNoFight)
        world.reportScriptHit(event)
        // Archery levels on the bow's base WEAP damage
        // (<https://en.uesp.net/wiki/Skyrim:Leveling>), and the target takes the armor
        // half, as for a swing.
        world.reportSkillUse(SkillUseEvent(
            actor: projectile.shooter,
            action: .weaponHit(.bow),
            amount: arrow.damage.bowDamage
        ))
        if !result.damage.wasBlocked {
            world.reportSkillUse(SkillUseEvent(
                actor: target, action: .armorHit, amount: result.damage.incoming
            ))
        }
        applyBowEnchantment(arrow, projectile: projectile, impact: impact, world: world)
        world.applyWeaponPoison(WeaponPoisonHit(
            attacker: projectile.shooter, weapon: arrow.weapon, target: target
        ))
        return (result, result.isDeflected ? nil : (arrow, target))
    }

    /// The victim of a projectile a script placed reacts to the cause set on the projectile
    /// (docs/skyrim/physics/traps.md#the-cause-of-a-trap).
    private func blameCause(of projectile: LiveProjectile, impact: ProjectileImpact) {
        guard
            projectile.payload == .bare, let target = impact.target,
            let world = explosions?.world,
            let cause = world.objectCause(of: projectile.shooter)
        else { return }
        world.noteTrapHit(on: target, by: cause, damage: 0)
    }

    /// Fires the bow's enchantment where an arrow struck an actor. Only a contact
    /// enchantment fires, and its charge was paid at launch.
    private func applyBowEnchantment(
        _ arrow: ArrowPayload,
        projectile: LiveProjectile,
        impact: ProjectileImpact,
        world: any ProjectileWorld
    ) {
        guard
            let profile = arrow.enchantment, profile.isContact,
            let target = impact.target
        else { return }
        var hit = WeaponEnchantmentHit(
            profile: profile,
            attacker: projectile.shooter,
            struck: target,
            at: impact.position,
            candidates: world.projectileTargets(),
            settings: areaSettings
        )
        hit.isPaid = true
        _ = world.applyWeaponEnchantment(hit)
    }

    /// One landed spell's effect list, applied to whatever it reached.
    ///
    /// A spell that struck geometry rather than an actor still applies: its
    /// area entries reach whoever was standing near the wall. One that reaches
    /// nobody reports nil, which is what an area of zero against a wall is.
    @discardableResult
    func applySpell(
        _ projectile: LiveProjectile, impact: ProjectileImpact, sendsHitEvent: Bool = true
    ) -> SpellHitReport? {
        guard var payload = projectile.payload.spell, let world else { return nil }
        payload.isFromProjectile = true
        payload.skipsAreaSearch = explosions?.spec(of: projectile.profile)?.isChain == true
        let targets = SpellHitTargeting.targets(
            of: payload,
            landing: (impact.position, impact.target),
            candidates: world.projectileTargets(),
            excluding: projectile.shooter,
            settings: areaSettings
        )
        guard !targets.isEmpty else {
            world.spellLanded(payload, at: impact.position)
            return nil
        }
        if let struck = impact.target, payload.sendsHitEvent, sendsHitEvent {
            // `akSource` is left nil rather than filled with the spell: the
            // event carries a `FormID` and a cast spell is addressed by
            // `ReferenceKey`, which is a load-order identity a raw FormID
            // cannot round-trip. The PROJ is named, which is what tells a
            // handler this was a spell rather than a blade.
            var event = ScriptHitEvent(
                target: struck,
                aggressor: projectile.shooter,
                source: nil,
                projectile: projectile.profile.projectile
            )
            event.causesPain = payload.causesPain
            world.reportScriptHit(event)
        }
        return world.applySpellHit(SpellHit(
            payload: payload, targets: targets, impact: impact.position
        ))
    }

    /// The `IPCT` hazard the shot's impact data set picks for the surface struck, placed
    /// with the shooter as its creator.
    private func placeImpactHazard(
        of projectile: LiveProjectile, dataSet: FormID?, at impact: ProjectileImpact,
        material: FormID?
    ) {
        guard
            let world, let impacts, let dataSet,
            let hazard = impacts.impact(dataSet: dataSet, material: material)?.hazard
        else { return }
        var launch = projectile.payload.spell.map { HazardLaunch(payload: $0) }
            ?? HazardLaunch(creator: projectile.shooter, area: 0, duration: 0)
        launch.fromProjectile = true
        launch.surface = impact.normal.map { HazardSurface(normal: $0) }
        world.placeImpactHazard(hazard, at: impact.position, launch: launch)
    }

    /// The IPCT chain for a hit, played where the world can play it. A weapon's shot on an
    /// actor leaves blood, from the weapon's or the race's set, and no mark of its own.
    func playImpact(
        of impact: ProjectileImpact, projectile: LiveProjectile, isBlocked: Bool = false
    ) {
        guard let world, let impacts else { return }
        let payload = projectile.payload
        // A spell shows its MGEF impact data set, an arrow its bow's `INAM`.
        let material = material(of: impact, isBlocked: isBlocked, world: world)
        let dataSet = payload.spell?.launchedImpactDataSet ?? payload.arrow?.impactDataSet
        placeImpactHazard(of: projectile, dataSet: dataSet, at: impact, material: material)
        // Only the projectile's own data makes the event, with or without a sound to play.
        if let heard = dataSet.flatMap({ impacts.namedImpact(dataSet: $0, material: material) }) {
            world.noteProjectileSound(
                level: heard.effect?.soundLevel, at: impact.position, by: projectile.shooter
            )
        }
        let played = if let arrow = payload.arrow, impact.target != nil, !isBlocked {
            impacts.resolveHit(
                dataSet: MeleeImpactChoice.dataSet(
                    weapon: (arrow.weapon, arrow.impactDataSet),
                    raceSet: world.unarmedImpactDataSet(of: projectile.shooter), blocked: false
                ),
                material: material
            )
        } else {
            dataSet.flatMap { impacts.resolve(dataSet: $0, material: material) }
        }
        guard var resolved = played else { return }
        // The marks of a weapon's shot on an actor are blood, and a blocked one draws none.
        resolved.isWeaponShot = payload.arrow != nil && !isBlocked
        resolved.target = impact.target
        resolved.attacker = projectile.shooter
        resolved.surfaceNormal = impact.normal
        resolved.direction = projectile.state.velocity
        world.playProjectileImpact(resolved, at: impact.position)
    }

    /// Sets off the projectile's explosion at `position`. A spell's projectile is a spell
    /// cause; anything else is a projectile cause.
    private func detonateExplosion(of projectile: LiveProjectile, impact: ProjectileImpact) {
        let position = impact.position
        guard
            let explosions,
            let spec = explosions.spec(of: projectile.profile)
        else { return }
        let skill = projectile.payload.arrow == nil
            ? nil : world?.explosiveShotSkill(of: projectile.shooter)
        let cause = explosions.world?.objectCause(of: projectile.shooter)
        var origin = ExplosionOrigin(
            shooter: projectile.shooter, skill: skill, direction: impact.normal,
            location: projectile.location, struck: impact.reference,
            rotation: projectile.modelRotation, cause: cause
        )
        origin.weapon = projectile.payload.arrow?.weapon
        _ = explosions.detonate(
            spec, at: position, cause: projectile.payload.spell == nil ? .projectile : .spell,
            origin: origin
        )
        world?.noteProjectileSound(
            level: spec.soundLevel, at: position, by: cause ?? projectile.shooter
        )
    }

    func damageStruckObject(_ projectile: LiveProjectile, impact: ProjectileImpact) {
        guard
            !impact.isActor, !projectile.hasBounced,
            projectile.payload.arrow?.options.contains(.dealsNoDamage) != true,
            let reference = impact.reference
        else { return }
        world?.applyProjectileDestruction(
            projectile.payload.destructionDamage, to: reference, by: projectile.shooter
        )
    }
}

/// Pushes the loose body a projectile struck.
@MainActor
struct ProjectileBodyPush {
    let explosions: ExplosionRuntime?

    /// Pushes the loose body a projectile struck by its `PROJ` impact force, along its flight.
    func pushStruckBody(_ projectile: LiveProjectile, impact: ProjectileImpact) {
        guard
            !impact.isActor, let reference = impact.reference,
            let impulses = explosions?.impulses, let world = impulses.world,
            let body = world.impulseBodies().first(where: { $0.reference == reference }),
            let push = GameplayImpulse.projectile(
                impactForce: projectile.profile.impactForce,
                impact: (projectile.state.velocity, impact.position), body: body,
                settings: impulses.settings
            )
        else { return }
        world.applyBodyImpulse(push)
        impulses.record(.push(body.key, impulse: simd_length(push.linear), cause: .projectile))
    }
}
