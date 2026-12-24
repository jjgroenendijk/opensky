// What a cone does to the objects its sphere overlaps, besides actors: it pushes loose
// bodies, casts its spell on activators, flora, furniture, doors, and containers, sends
// `OnHit` to trigger volumes on every step, and detonates runes.
// See docs/skyrim/magic/spell-delivery.md#cones-and-walls.

import Foundation
import OpenSkyCombatInterface
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyPhysics
import simd

/// A placed object a cone handles on its own, with its world bounds.
nonisolated public struct ConeObject: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// An activator, talking activator, flora, furniture, door, or container.
        case spellTarget
        /// A trigger volume: it gets `OnHit` and nothing more.
        case hitEventOnly
    }

    public let key: ReferenceKey
    public let reference: FormID
    public let bounds: ModelBounds
    public let kind: Kind
    /// The activator's `KNAM`: a trigger's `OnHit` needs a spell with this keyword.
    public var keyword: ReferenceKey?
    /// A keyed trigger whose base also takes a cone's spell, such as an activator.
    public var takesSpell = false

    public init(key: ReferenceKey, reference: FormID, bounds: ModelBounds, kind: Kind) {
        self.key = key
        self.reference = reference
        self.bounds = bounds
        self.kind = kind
    }
}

extension ProjectileAreaHits {
    /// Handles the bodies and objects the cone's sphere overlaps on this step.
    func coneObjects(of projectile: inout LiveProjectile, from previous: SIMD3<Float>) {
        let sphere = ConeSphere(
            from: previous, to: projectile.position,
            radius: projectile.profile.coneRadius(travelled: projectile.state.travelled)
        )
        ConeEffects(owner: owner).pushBodies(of: &projectile, sphere: sphere)
        triggerRunes(by: projectile, sphere: sphere)
        guard let objects = owner.explosions?.world?.coneObjects(overlapping: sphere.bounds)
        else { return }
        for object in objects {
            guard let contact = sphere.contact(withBox: object.bounds) else { continue }
            switch handling(of: object, by: projectile) {
            case .hitEventOnly:
                ConeEffects(owner: owner).sendHit(of: projectile, to: object)
            case .spellTarget where projectile.coneHandled.insert(object.key).inserted:
                ConeEffects(owner: owner).castSpell(of: projectile, on: object, at: contact)
            case .spellTarget, nil:
                break
            }
        }
    }

    /// Damages the first object on the cone's middle line once the cone's front reaches it.
    /// See docs/skyrim/scripting/papyrus-destruction.md#spell-projectiles.
    func damageFirstObject(of projectile: inout LiveProjectile) {
        guard let world = owner.world, let looked = projectile.coneFront else { return }
        let travelled = projectile.state.travelled
        let front = travelled + projectile.profile.coneRadius(travelled: travelled)
        guard front > looked else { return }
        let direction = projectile.launchDirection
        let hit = world.sweepProjectile(ShapeSweepQuery.sphere(
            center: projectile.launchPosition + direction * looked, radius: 0,
            direction: direction, maximumDistance: front - looked
        ))
        projectile.coneFront = hit == nil ? front : nil
        guard let object = hit?.reference else { return }
        world.applyProjectileDestruction(
            projectile.payload.destructionDamage, to: object, by: projectile.shooter
        )
    }

    /// A keyed trigger the spell lacks the keyword for is handled like any other object.
    private func handling(
        of object: ConeObject, by projectile: LiveProjectile
    ) -> ConeObject.Kind? {
        guard object.kind == .hitEventOnly, let keyword = object.keyword else { return object.kind }
        let forms = projectile.payload.spell?.keywordForms ?? []
        if let world = owner.explosions?.world, world.formsHaveKeyword(forms, keyword: keyword) {
            return .hitEventOnly
        }
        return object.takesSpell ? .spellTarget : nil
    }

    /// What a cone does to what it meets: pushes bodies, sends `OnHit`, casts its spell.
    struct ConeEffects {
        let owner: ProjectileRuntime

        func pushBodies(of projectile: inout LiveProjectile, sphere: ConeSphere) {
            guard
                let explosions = owner.explosions, let impulses = explosions.impulses,
                let bodies = impulses.world, let world = owner.world
            else { return }
            for body in bodies.impulseBodies() where !projectile.coneHandled.contains(body.key) {
                guard let contact = sphere.contact(
                    withSphere: body.position,
                    radius: body.boundingRadius
                )
                else { continue }
                projectile.coneHandled.insert(body.key)
                let line = ConeObjectLine(from: projectile.launchPosition, to: contact)
                guard
                    line.isClear(sweep: { world.sweepProjectile($0) }, ignoring: nil),
                    let push = GameplayImpulse.cone(
                        force: (projectile.profile.impactForce, explosions.nextSpin()),
                        line: (projectile.launchPosition, contact), body: body,
                        settings: impulses.settings
                    )
                else { continue }
                bodies.applyBodyImpulse(push)
                impulses.record(.push(body.key, impulse: simd_length(push.linear), cause: .cone))
            }
        }

        /// `OnHit` with the shooter, the arrow's weapon if any, and the `PROJ`; flags false.
        func sendHit(of projectile: LiveProjectile, to object: ConeObject) {
            sendHit(of: projectile, to: object.key)
        }

        func sendHit(of projectile: LiveProjectile, to target: ReferenceKey) {
            owner.world?.reportScriptHit(ScriptHitEvent(
                target: target, aggressor: projectile.shooter,
                source: projectile.payload.arrow?.weapon, projectile: projectile.profile.projectile
            ))
        }

        /// The cone's spell, through the normal step of a projectile hit, with no `OnHit`.
        func castSpell(
            of projectile: LiveProjectile, on object: ConeObject, at contact: SIMD3<Float>
        ) {
            guard let world = owner.world, let payload = projectile.payload.spell else { return }
            let line = ConeObjectLine(from: projectile.launchPosition, to: contact)
            guard line.isClear(sweep: { world.sweepProjectile($0) }, ignoring: object.reference)
            else { return }
            let targets = SpellHitTargeting.targets(
                of: payload, landing: (contact, object.key),
                candidates: world.projectileTargets(), excluding: projectile.shooter,
                settings: owner.areaSettings
            )
            world.applySpellHit(SpellHit(payload: payload, targets: targets, impact: contact))
        }
    }
}

/// The cone's sphere swept over one step.
nonisolated struct ConeSphere {
    let from: SIMD3<Float>
    let to: SIMD3<Float>
    let radius: Float

    var bounds: ModelBounds {
        let reach = SIMD3<Float>(repeating: max(radius, 0))
        return ModelBounds(min: simd_min(from, to) - reach, max: simd_max(from, to) + reach)
    }

    /// The point of the body sphere nearest the cone, or nil when they do not touch.
    func contact(withSphere center: SIMD3<Float>, radius bodyRadius: Float) -> SIMD3<Float>? {
        let axis = nearestPoint(to: center)
        let offset = axis - center
        let distance = simd_length(offset)
        guard distance <= radius + max(bodyRadius, 0) else { return nil }
        guard distance > 0.001 else { return center }
        return center + offset / distance * min(max(bodyRadius, 0), distance)
    }

    /// The point of the box nearest the cone, or nil when they do not touch.
    func contact(withBox box: ModelBounds) -> SIMD3<Float>? {
        // Two passes: the axis point nearest the box centre, then the box point nearest it.
        let axis = nearestPoint(to: (box.min + box.max) / 2)
        let point = simd_clamp(axis, box.min, box.max)
        let near = nearestPoint(to: point)
        let closest = simd_clamp(near, box.min, box.max)
        return simd_distance(closest, near) <= radius ? closest : nil
    }

    func nearestPoint(to point: SIMD3<Float>) -> SIMD3<Float> {
        let segment = to - from
        let lengthSquared = simd_length_squared(segment)
        guard lengthSquared > 0 else { return to }
        let along = simd_clamp(simd_dot(point - from, segment) / lengthSquared, 0, 1)
        return from + segment * along
    }
}

/// The one ray from the cone's launch point to an object's contact point.
nonisolated struct ConeObjectLine {
    /// A hit this close to the contact point is the object's own surface.
    static let surfaceTolerance: Float = 1

    let from: SIMD3<Float>
    let to: SIMD3<Float>

    /// Clear when nothing short of the contact point is hit, or only `ignoring` is.
    func isClear(sweep: (ShapeSweepQuery) -> ShapeSweepHit?, ignoring object: FormID?) -> Bool {
        let offset = to - from
        let length = simd_length(offset)
        guard length > Self.surfaceTolerance, let hit = sweep(ShapeSweepQuery.sphere(
            center: from, radius: 0, direction: offset / length, maximumDistance: length
        )) else { return true }
        if let object, hit.reference == object { return true }
        return hit.distance >= length - Self.surfaceTolerance
    }
}
