// The world of the archery runtime and its projectiles. Each answer reads a combat
// part or one `CombatWorld` member.

import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPhysics
import OpenSkyProgressionInterface
import OpenSkyWorldState
import simd

/// What the archery and projectile runtimes read and change, over the shared state.
final class CombatProjectileWorldPart: CombatSharedPart, ProjectileWorld {
    var projectileShooter: ProjectileShooter {
        shared.world.playerShooter ?? ProjectileShooter(
            key: .player, origin: SIMD3(), aim: SIMD3(1, 0, 0),
            isFirstPerson: true, location: nil
        )
    }

    /// The candidates are the living actors in sight that are hostile to the player or its
    /// teammates, without the mount it rides. It needs a drawn weapon or a teammate.
    func projectileAutoAim(from shooter: ProjectileShooter) -> ProjectileAimCandidate? {
        AimAndDamage(owner: self).projectileAutoAim(from: shooter)
    }

    func projectileAimPoint(
        from shooter: ProjectileShooter, pick: ProjectileAimCandidate?
    ) -> SIMD3<Float>? {
        AimAndDamage(owner: self).projectileAimPoint(from: shooter, pick: pick)
    }

    func arrowLaunchPoint(isBolt: Bool) -> SIMD3<Float>? {
        guard let player = shared.world.playerAttacker else { return nil }
        return NPCLaunchNode.origin(
            node: shared.world.launchNodePoint(
                of: .player, named: isBolt ? NPCLaunchNode.crossbow : NPCLaunchNode.weapon
            ),
            feet: player.feet
        )
    }

    /// The player is a target like every other actor; a shot leaves out its own shooter.
    func projectileTargets() -> [MeleeTarget] {
        let others = shared.world.residentActors()
            .map { MeleeTarget(key: $0.key, feet: $0.feet) }
        guard let player = shared.world.playerAttacker else { return others }
        return others + [
            MeleeTarget(key: player.key, feet: player.feet, capsule: player.capsule)
        ]
    }

    func sweepProjectile(_ query: ShapeSweepQuery) -> ShapeSweepHit? {
        shared.world.movement.sweep(query)
    }

    func sweepProjectile(_ query: ShapeSweepQuery, meeting layers: Set<UInt8>?) -> ShapeSweepHit? {
        shared.world.movement.sweep(query, meeting: layers)
    }

    /// A shot no wielder fired, such as a dart trap's, takes no perks or sneak bonus.
    @discardableResult
    func applyProjectileDamage(
        _ amount: Float, to target: ReferenceKey, from shooter: ReferenceKey
    ) -> Bool {
        landArrow(ArrowBlow(amount, to: target, from: shooter)).landed
    }

    func projectileIsSneakAttack(by shooter: ReferenceKey, on target: ReferenceKey) -> Bool {
        shared.strikes.isSneakAttack(by: shooter, on: target)
    }

    func projectileLaunched(_ projectile: LiveProjectile) {
        if projectile.payload.arrow != nil {
            shared.world.gearReads.breakConcealment(of: projectile.shooter)
        }
        if let weapon = projectile.payload.arrow?.weapon {
            shared.pendingCommands.append(.weaponFired(
                weapon, by: projectile.shooter, at: projectile.launchPosition,
                firstPerson: projectile.firedInFirstPerson
            ))
        }
        let visuals = projectile.profile.visuals
        if let length = projectile.beamLength {
            shared.pendingCommands.append(.beamLaunched(
                visuals, shooter: projectile.shooter, at: projectile.launchPosition,
                along: projectile.launchDirection, length: length
            ))
        }
        guard visuals.hasMuzzleFlash else { return }
        shared.pendingCommands.append(.muzzleFlash(
            visuals, at: projectile.launchPosition, along: projectile.launchDirection
        ))
    }

    func playProjectileImpact(_ impact: ResolvedMeleeImpact, at position: SIMD3<Float>) {
        var mark = impact
        mark.isProjectileMark = true
        shared.pendingCommands.append(.playImpact(mark, at: position))
    }

    func placeImpactHazard(_ hazard: FormID, at position: SIMD3<Float>, launch: HazardLaunch) {
        shared.pendingCommands.append(.placeLaunchedHazard(hazard, at: position, launch: launch))
    }

    func noteProjectileSound(level: UInt32?, at position: SIMD3<Float>, by shooter: ReferenceKey) {
        shared.pendingCommands.append(.detectionEvent(owner: shooter, level: level, at: position))
    }

    /// False on an empty quiver, which is ordinary play: the shot does not happen.
    @discardableResult
    func consumeArrow(_ ammunition: FormID) -> Bool {
        shared.world.gearReads.removeOneFromPlayer(ammunition)
    }

    /// A stuck arrow is a spawned `AMMO` at the impact point.
    @discardableResult
    func spawnStuckProjectile(_ arrow: StuckProjectile) -> ReferenceKey? {
        var spawn = ReferenceSpawnState(
            base: arrow.base,
            location: arrow.location,
            placement: arrow.placement,
            count: 1
        )
        spawn.model = arrow.model
        guard
            let key = shared.world.movement.spawn(
                spawn, in: arrow.location, isLoose: arrow.bounceVelocity != nil
            )
        else { return nil }
        shared.stuckKeys.insert(key)
        return key
    }

    func arrowHostPart(of host: FormID, near point: SIMD3<Float>) -> Int? {
        shared.world.movement.arrowHostPart(of: host, near: point)
    }

    func arrowHostPose(of host: FormID, part: Int?) -> float4x4? {
        shared.world.movement.arrowHostPose(of: host, part: part)
    }

    func poseStuckArrows(_ poses: [ReferenceKey: PlacedReference.Placement]) {
        shared.world.movement.poseStuckArrows(poses)
    }

    func settleStuckArrow(_ key: ReferenceKey, at placement: PlacedReference.Placement) {
        shared.world.movement.settleStuckArrow(key, at: placement)
    }

    func throwArrow(_ key: ReferenceKey, velocity: SIMD3<Float>) -> ThrownArrowState {
        shared.world.movement.throwSpawned(key, velocity: velocity)
    }

    /// An actor in bleedout is awake; a dead one keeps its arrows.
    func projectileHost(_ actor: ReferenceKey) -> ProjectileHost {
        if actor == .player { return .awake }
        guard let seen = shared.world.residentActor(key: actor) else { return .gone }
        if shared.world.actorIsChild(actor) { return .holdsNone }
        return seen.isDead ? .still : .awake
    }

    func removeStuckProjectile(_ key: ReferenceKey) {
        guard shared.stuckKeys.remove(key) != nil else { return }
        shared.pendingCommands.append(.removeReference(key))
    }

    func residentProjectileCells() -> Set<CellSceneLocation> {
        shared.world.movement.residentCells()
    }

    @discardableResult
    func raiseArcheryEvent(_ name: String) -> Bool {
        raiseCombatEvent(name, on: nil)
    }

    @discardableResult
    func giveRecoveredArrow(_ ammunition: FormID, to target: ReferenceKey) -> Bool {
        guard shared.items?.definition(ammunition)?.isPlayable ?? true else { return false }
        return shared.world.gearReads.addItem(ammunition, count: 1, to: target)
    }

    func showArcheryNotice(_ text: String) {
        shared.pendingCommands.append(.showNotification(text))
    }

    /// Hunter's Discipline doubles the chance through this entry point.
    func arrowRecoveryMultiplier(of shooter: ReferenceKey) -> Float {
        shared.perks.arrowRecoveryMultiplier(of: shooter)
    }
}

extension CombatProjectileWorldPart {
    func makeRuntime(_ data: CombatSessionData) -> ArcheryRuntime {
        let projectiles = ProjectileRuntime(settings: data.archery, world: self)
        projectiles.impacts = data.impacts
        projectiles.explosions = shared.explosions
        projectiles.arrows = data.arrows
        projectiles.magicWorld = data.magicWorld
        return ArcheryRuntime(settings: data.archery, projectiles: projectiles, world: self)
    }
}

extension CombatProjectileWorldPart.AimAndDamage {
    func projectileAutoAim(from shooter: ProjectileShooter) -> ProjectileAimCandidate? {
        let world = owner.shared.world
        guard let fovY = world.playerViewFOVYRadians else { return nil }
        let actors = world.residentActors()
        guard
            owner.shared.melee?.isWeaponInHand == true
            || actors.contains(where: { world.isPlayerTeammate($0.key) })
        else { return nil }
        let mount = world.playerMount
        let candidates = actors.filter { actor in
            !actor.isDead && actor.key != mount
                && (world.hostility(of: actor.key) == .hostile
                    || world.isPlayerTeammate(actor.key))
                && isInSight(actor)
        }
        .map { actor in
            let radius = actor.capsule.height * actor.scale / 2
            return ProjectileAimCandidate(
                key: actor.key, centre: actor.feet + SIMD3(0, 0, radius),
                halfWidth: world.flatHalfSize(of: actor.key)?.x ?? actor.capsule.radius,
                radius: radius
            )
        }
        return ProjectileAutoAim.pick(
            candidates, from: shooter.viewOrigin, forward: shooter.aim,
            view: ProjectileAimView(fovYRadians: fovY, aspect: world.playerViewAspect ?? 1)
        )
    }

    /// Whether the player's character sees `actor`: from its eyes, not from the camera.
    private func isInSight(_ actor: CombatActorObservation) -> Bool {
        guard let player = owner.shared.world.playerAttacker else { return false }
        let eyes = player.feet + SIMD3(0, 0, player.capsule.eyeHeight)
        guard ProjectileAutoAim.isInCone(actor.feet, eyes: eyes, yaw: player.facing) else {
            return false
        }
        let height = actor.capsule.eyeHeight * actor.scale
        return ProjectileAutoAim.sightShares.contains { share in
            owner.clearLine(from: eyes, to: actor.feet + SIMD3(0, 0, share * height))
        }
    }

    /// The centre of the pick, unless the right hand holds a bow, crossbow, or staff and the
    /// crosshair ray meets the pick first. Then, and with no pick, it is the point the ray
    /// ends at, which only third person uses.
    func projectileAimPoint(
        from shooter: ProjectileShooter, pick: ProjectileAimCandidate?
    ) -> SIMD3<Float>? {
        guard let pick else {
            return shooter.isFirstPerson ? nil : crosshairHit(from: shooter, pick: nil).point
        }
        guard owner.shared.gear.rightHandShoots else { return pick.centre }
        let hit = crosshairHit(from: shooter, pick: pick.key)
        guard hit.actor == pick.key else { return pick.centre }
        return shooter.isFirstPerson ? nil : hit.point
    }

    /// Statics, moving statics, clutter, trees, props, terrain, and the ground.
    private static let crosshairLayers: Set<UInt8> = [1, 2, 4, 9, 10, 13, 17]

    /// Where the crosshair ray ends. With a pick, the other actors let it pass.
    private func crosshairHit(
        from shooter: ProjectileShooter, pick: ReferenceKey?
    ) -> (point: SIMD3<Float>, actor: ReferenceKey?) {
        let start = shooter.viewOrigin
        let end = start + ProjectileFlight.normalized(shooter.aim) * ProjectileAutoAim.range
        let hit = ProjectileImpactQuery.first(
            step: ProjectileStep(from: start, to: end, radius: 0),
            targets: owner.projectileTargets().filter { pick == nil || $0.key == pick },
            shooter: .player,
            sweep: { owner.sweepProjectile($0, meeting: Self.crosshairLayers) }
        )
        return (hit?.position ?? end, hit?.target)
    }

    /// The bow or crossbow behind a shot. Nil for a shooter that holds none, such as a trap,
    /// whose arrow lands with its own damage. The player's shot always counts as a bow's.
    func shotWeapon(
        of shooter: ReferenceKey
    ) -> (item: FormID?, handType: CombatHandType)? {
        if shooter == owner.projectileShooter.key {
            let weapon = owner.shared.gear.playerWeapon()
            let isCrossbow = CombatHandType(weapon: weapon?.animationType) == .crossbow
            return (weapon?.formID, isCrossbow ? .crossbow : .bow)
        }
        guard let items = owner.shared.items else { return nil }
        for worn in owner.shared.world.gearReads.equippedItems(of: shooter) {
            let handType = items.weapon(worn.item)
                .map { CombatHandType(weapon: $0.animationType) }
            if let handType, handType == .bow || handType == .crossbow {
                return (worn.item, handType)
            }
        }
        return nil
    }
}
