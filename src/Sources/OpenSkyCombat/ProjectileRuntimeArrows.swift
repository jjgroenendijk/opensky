// What a landed arrow does after its damage: it stands in the world, hangs on an actor, or
// bounces off as a loose object. A satellite of `ProjectileRuntime`.
// See docs/skyrim/combat/projectiles.md#pick-up-bounce-and-stick-in-the-game.

import Foundation
public import OpenSkyCombatInterface
public import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyPhysics
import simd

/// The clock of the projectiles that hang on actors, and the recovery roll.
struct HungProjectiles {
    /// How often the game looks for the ones whose time is over, in seconds.
    static let lookSeconds: Float = 1

    var now: Float = 0
    var sinceLook: Float = 0
    var nextID = 1
    var recoveredCount = 0
    var random = ConditionRandom()
}

extension ProjectileLandings {
    /// Leaves the projectile where it hit. An arrow in the world is an object to take; one in
    /// an actor, and a spell's missile anywhere, is only a picture.
    func stick(_ projectile: LiveProjectile, at impact: ProjectileImpact) -> Bool {
        guard let world = owner.world else { return false }
        if let target = impact.target {
            return hang(projectile, on: target, at: impact, world: world)
        }
        guard projectile.payload.arrow != nil else {
            return hangInWorld(projectile, at: impact)
        }
        guard
            let arrow = standing(
                projectile, at: stuckPosition(of: projectile, from: impact.position), on: impact
            )
        else { return false }
        return place(arrow, in: world) != nil
    }

    /// Sends the arrow off the surface as a loose object. False when it cannot be placed.
    func bounce(_ projectile: LiveProjectile, off impact: ProjectileImpact) -> Bool {
        guard
            let world = owner.world,
            var arrow = standing(projectile, at: impact.position, on: impact)
        else { return false }
        let share = owner.arrows.bounceSpeedShare
        arrow.bounceVelocity = Self.reflected(projectile.state.velocity, about: impact.normal)
            * projectile.profile.speed * (share.isFinite ? max(0, share) : 0)
        guard let key = place(arrow, in: world) else { return false }
        owner.thrown.append(key)
        return true
    }

    /// Gives each bounced arrow its speed once its body is there, and removes one whose model
    /// has no body.
    func launchThrownArrows() {
        guard let world = owner.world, !owner.thrown.isEmpty else { return }
        var bodiless: Set<ReferenceKey> = []
        owner.thrown = owner.thrown.filter { key in
            guard let velocity = owner.stuck.first(where: { $0.key == key })?.arrow.bounceVelocity
            else { return false }
            switch world.throwArrow(key, velocity: velocity) {
            case .waiting: return true
            case .thrown: return false
            case .bodiless:
                bodiless.insert(key)
                return false
            }
        }
        owner.removeStuckArrows(owner.stuck.indices.filter { index in
            owner.stuck[index].key.map(bodiless.contains) ?? false
        })
    }

    private func standing(
        _ projectile: LiveProjectile, at position: SIMD3<Float>, on impact: ProjectileImpact
    ) -> StuckProjectile? {
        guard
            let base = projectile.payload.arrow?.ammunition, let location = projectile.location
        else { return nil }
        var arrow = StuckProjectile(
            base: base, location: location, position: position,
            rotation: ProjectilePose.angles(along: projectile.state.velocity),
            host: impact.reference, activation: projectile.profile.activation
        )
        arrow.model = projectile.profile.visuals.model
        return arrow
    }

    /// Spawns `arrow`; past the limit the one that finished first goes.
    private func place(_ arrow: StuckProjectile, in world: any ProjectileWorld) -> ReferenceKey? {
        guard let key = world.spawnStuckProjectile(arrow) else { return nil }
        var arrow = arrow
        arrow.hold = hold(of: arrow, in: world)
        owner.stuck.append((arrow, key))
        trimStuck(to: ProjectileRuntime.stuckLimit)
        return key
    }

    /// `contact` pushed `fCombatMissileStickDepth` along the flight, or the bolt depth for a
    /// crossbow bolt.
    func stuckPosition(
        of projectile: LiveProjectile, from contact: SIMD3<Float>
    ) -> SIMD3<Float> {
        let velocity = projectile.state.velocity
        let speed = simd_length(velocity)
        let depth = projectile.isBolt ? owner.arrows.boltStickDepth : owner.arrows.stickDepth
        guard speed > 0, depth.isFinite else { return contact }
        return contact + velocity / speed * max(0, depth)
    }

    /// `velocity`'s direction mirrored about `normal`; straight back without one.
    static func reflected(_ velocity: SIMD3<Float>, about normal: SIMD3<Float>?) -> SIMD3<Float> {
        let length = simd_length(velocity)
        guard length > 0, length.isFinite else { return SIMD3(0, 0, 1) }
        let direction = velocity / length
        guard let normal, simd_length(normal) > 0 else { return -direction }
        let unit = simd_normalize(normal)
        return direction - 2 * simd_dot(direction, unit) * unit
    }
}

// MARK: - On an actor

extension ProjectileLandings {
    /// Hangs the flight model on the struck node and pulls out the actor's oldest one past
    /// the limit.
    private func hang(
        _ projectile: LiveProjectile, on target: ReferenceKey, at impact: ProjectileImpact,
        world: any ProjectileWorld
    ) -> Bool {
        guard world.projectileHost(target) != .holdsNone else { return false }
        if let arrow = projectile.payload.arrow {
            recoverArrow(arrow, from: projectile.shooter, into: target, world: world)
        }
        // A missile's own contact names no node.
        let struck = impact.node == nil ? bodyStrike(of: projectile, at: impact) : nil
        guard
            let node = impact.node ?? struck?.node, let model = projectile.profile.visuals.model
        else { return false }
        let pose = stuckPose(of: projectile, from: struck?.position ?? impact.position)
        append(.node(node.name, of: target, local: node.toWorld.inverse * pose), model: model)
        let held = owner.hung.filter { $0.actor == target }.map(\.id)
        let excess = Set(held.dropLast(max(0, owner.arrows.arrowsPerActor)))
        owner.hung.removeAll { excess.contains($0.id) }
        return true
    }

    private func hangInWorld(_ projectile: LiveProjectile, at impact: ProjectileImpact) -> Bool {
        guard let model = projectile.profile.visuals.model, let location = projectile.location
        else { return false }
        append(
            .world(stuckPose(of: projectile, from: impact.position), in: location), model: model
        )
        return true
    }

    private func append(_ place: HungProjectile.Place, model: String) {
        owner.hung.append(HungProjectile(
            id: owner.hanging.nextID, place: place, model: model, hungAt: owner.hanging.now
        ))
        owner.hanging.nextID += 1
    }

    private func stuckPose(
        of projectile: LiveProjectile, from contact: SIMD3<Float>
    ) -> float4x4 {
        ProjectilePose.matrix(
            at: stuckPosition(of: projectile, from: contact),
            along: projectile.state.velocity, scale: projectile.profile.visuals.scale
        )
    }

    /// Looks about once a second: an arrow's time runs only while its actor is awake, and it
    /// leaves with an actor that is gone.
    func ageHungProjectiles(by frameTime: Float) {
        let step = frameTime.isFinite ? max(0, frameTime) : 0
        owner.hanging.now += step
        owner.hanging.sinceLook += step
        for index in owner.hung.indices {
            owner.hung[index].advanceFade(by: step)
        }
        guard owner.hanging.sinceLook >= HungProjectiles.lookSeconds else { return }
        let elapsed = owner.hanging.sinceLook
        owner.hanging.sinceLook = 0
        guard let world = owner.world, !owner.hung.isEmpty else { return }
        let oldest = owner.arrows.attachedAgeMax.isFinite ? max(0, owner.arrows.attachedAgeMax) : 0
        let resident = world.residentProjectileCells()
        owner.hung = owner.hung.compactMap { projectile in
            switch projectile.place {
            case let .world(_, location):
                return resident.isEmpty || resident.contains(location) ? projectile : nil
            case let .node(_, actor, _):
                var projectile = projectile
                switch world.projectileHost(actor) {
                case .gone: return nil
                case .awake: projectile.age += min(elapsed, owner.hanging.now - projectile.hungAt)
                case .still, .holdsNone: break
                }
                guard projectile.age >= oldest else { return projectile }
                if projectile.isFaded { return nil }
                projectile.startFade()
                return projectile
            }
        }
    }

    /// UESP "Skyrim:Archery": an arrow that hits an actor joins its inventory with
    /// an `iArrowInventoryChance` percent chance, scaled by the shooter's perks.
    /// A dev shot carries no ammunition.
    private func recoverArrow(
        _ arrow: ArrowPayload, from shooter: ReferenceKey, into target: ReferenceKey,
        world: any ProjectileWorld
    ) {
        guard let ammunition = arrow.ammunition else { return }
        let chance = Float(owner.arrows.inventoryChance) * world
            .arrowRecoveryMultiplier(of: shooter)
        guard Float(owner.hanging.random.percent()) < chance else { return }
        if world.giveRecoveredArrow(ammunition, to: target) {
            owner.hanging.recoveredCount += 1
        }
    }

    /// The impact on the body of the actor that the arrow's line meets first. With none, the
    /// contact with the capsule stays (docs/skyrim/combat/projectiles.md#an-arrow-on-a-shield).
    func onBody(_ impact: ProjectileImpact, of projectile: LiveProjectile) -> ProjectileImpact {
        guard projectile.payload.arrow != nil else { return impact }
        return bodyStrike(of: projectile, at: impact).map(impact.moved) ?? impact
    }

    private func bodyStrike(
        of projectile: LiveProjectile, at impact: ProjectileImpact
    ) -> ActorBodyStrike? {
        let velocity = projectile.state.velocity
        guard
            let target = impact.target,
            simd_length(velocity) > 0, simd_length(velocity).isFinite
        else { return nil }
        let along = simd_normalize(velocity)
        return owner.world?.bodyStrike(on: target, along: RaySegment(
            origin: impact.position - along * Self.bodyLineReach, direction: along,
            maximumDistance: 2 * Self.bodyLineReach
        ))
    }

    /// How far the line reaches before and past the contact with the capsule.
    static let bodyLineReach: Float = 256
}

extension ProjectileRuntime {
    /// Removes the stuck arrows at `indices` from the world and from the registry.
    /// Internal, so `ProjectileRuntimeBounds.swift` can reach it.
    public func removeStuckArrows(_ indices: [Int]) {
        guard !indices.isEmpty else { return }
        let doomed = Set(indices)
        for index in indices.sorted() {
            guard let key = stuck[index].key else { continue }
            world?.removeStuckProjectile(key)
        }
        stuck = stuck.indices.filter { !doomed.contains($0) }.map { stuck[$0] }
    }

    /// A use of the stuck projectile `key`: the first use of one with Can Be Disabled
    /// disables it, and only one with Can Be Picked Up lets the take go on. Nil for
    /// a key that is no stuck projectile.
    public func activateStuck(_ key: ReferenceKey) -> StuckProjectileUse? {
        guard let index = stuck.firstIndex(where: { $0.key == key }) else { return nil }
        let rule = stuck[index].arrow.activation
        let disables = rule.canBeDisabled && !stuck[index].arrow.isDisabled
        stuck[index].arrow.isDisabled = stuck[index].arrow.isDisabled || disables
        return StuckProjectileUse(
            allowsPickUp: rule.canBePickedUp,
            disableSound: disables ? rule.disableSound : nil,
            position: stuck[index].arrow.position
        )
    }

    /// The record rules of the stuck projectile `key`, nil for any other reference.
    public func stuckActivation(_ key: ReferenceKey) -> ProjectileActivation? {
        stuck.first { $0.key == key }?.arrow.activation
    }

    /// Pulls out every projectile that hangs on `actor`: Papyrus `ClearExtraArrows`.
    /// Returns the count.
    @discardableResult
    public func removeArrows(hungOn actor: ReferenceKey) -> Int {
        let count = hung.count
        hung.removeAll { $0.actor == actor }
        return count - hung.count
    }
}
