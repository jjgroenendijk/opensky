// What a landed arrow does after its damage: how deep it sits, how long it stays in
// an actor, and whether the target keeps it. A satellite of `ProjectileRuntime`, which
// is at its body-length cap. See docs/skyrim/combat/projectiles.md, "After the impact".

import Foundation
public import OpenSkyCombatInterface
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
import simd

/// The arrows standing in actors, the clock they age on, and the recovery roll.
struct AttachedArrows {
    var now: Float = 0
    /// When each arrow in an actor comes out, by its spawned key.
    var expiry: [ReferenceKey: Float] = [:]
    /// The actor each of those arrows stands in.
    var holder: [ReferenceKey: ReferenceKey] = [:]
    var recoveredCount = 0
    var random = ConditionRandom()
}

extension ProjectileLandings {
    /// Leaves the arrow standing in what it hit, evicting the oldest at the cap. Only an
    /// arrow sticks; a spell projectile is spent on impact.
    func stick(
        _ projectile: LiveProjectile, at impact: ProjectileImpact, lying: Bool = false
    ) -> Bool {
        guard
            let world = owner.world,
            let base = projectile.payload.arrow?.ammunition,
            let location = projectile.location
        else { return false }
        let arrow = StuckProjectile(
            base: base,
            location: location,
            position: lying ? impact.position : stuckPosition(of: projectile, at: impact),
            rotation: ProjectileImpactQuery.stuckRotation(
                alongFlight: projectile.state.velocity
            ),
            host: impact.reference,
            activation: projectile.profile.activation
        )
        guard let key = world.spawnStuckProjectile(arrow) else { return false }
        owner.stuck.append((arrow, key))
        trackAttached(key, in: impact.isActor ? impact.target : nil)
        if owner.stuck.count > ProjectileRuntime.stuckLimit {
            owner
                .removeStuckArrows(Array(
                    owner.stuck.indices
                        .prefix(owner.stuck.count - ProjectileRuntime.stuckLimit)
                ))
        }
        return true
    }

    /// The contact point pushed `fCombatMissileStickDepth` along the flight, or the
    /// bolt depth for a crossbow bolt.
    func stuckPosition(of projectile: LiveProjectile, at impact: ProjectileImpact) -> SIMD3<Float> {
        let velocity = projectile.state.velocity
        let speed = simd_length(velocity)
        let depth = projectile.isBolt ? owner.arrows.boltStickDepth : owner.arrows.stickDepth
        guard speed > 0, depth.isFinite else { return impact.position }
        return impact.position + velocity / speed * max(0, depth)
    }

    /// Starts the `fAttachedArrowAgeMax` clock on an arrow that stuck in `actor`, and
    /// pulls out that actor's oldest arrows past the per-actor limit.
    func trackAttached(_ key: ReferenceKey, in actor: ReferenceKey?) {
        guard let actor else { return }
        let age = owner.arrows.attachedAgeMax.isFinite ? max(0, owner.arrows.attachedAgeMax) : 0
        owner.attached.expiry[key] = owner.attached.now + age
        owner.attached.holder[key] = actor
        let held = owner.stuck.indices.filter { index in
            owner.stuck[index].key.map { owner.attached.holder[$0] == actor } ?? false
        }
        owner.removeStuckArrows(Array(held.dropLast(max(0, owner.arrows.arrowsPerActor))))
    }

    /// Pulls out every arrow whose time in an actor has run out.
    func ageAttachedArrows(by frameTime: Float) {
        owner.attached.now += frameTime.isFinite ? max(0, frameTime) : 0
        guard !owner.attached.expiry.isEmpty else { return }
        let expired = owner.stuck.indices.filter { index in
            guard
                let key = owner.stuck[index].key,
                let end = owner.attached.expiry[key] else { return false }
            return end <= owner.attached.now
        }
        owner.removeStuckArrows(expired)
        let standing = Set(owner.stuck.compactMap(\.key))
        owner.attached.expiry = owner.attached.expiry.filter { standing.contains($0.key) }
        owner.attached.holder = owner.attached.holder.filter { standing.contains($0.key) }
    }

    /// UESP "Skyrim:Archery": an arrow that hits an actor joins its inventory with
    /// an `iArrowInventoryChance` percent chance, scaled by the shooter's perks.
    /// A dev shot carries no ammunition.
    func recoverArrow(
        _ arrow: ArrowPayload, from shooter: ReferenceKey, into target: ReferenceKey,
        world: any ProjectileWorld
    ) {
        guard let ammunition = arrow.ammunition else { return }
        let chance = Float(owner.arrows.inventoryChance) * world
            .arrowRecoveryMultiplier(of: shooter)
        guard Float(owner.attached.random.percent()) < chance else { return }
        if world.giveRecoveredArrow(ammunition, to: target) {
            owner.attached.recoveredCount += 1
        }
    }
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

    /// Pulls out every arrow standing in `host`: Papyrus `ClearExtraArrows`. Returns the count.
    @discardableResult
    public func removeArrows(stuckIn host: FormID) -> Int {
        let held = stuck.indices.filter { stuck[$0].arrow.host == host }
        removeStuckArrows(held)
        return held.count
    }
}
