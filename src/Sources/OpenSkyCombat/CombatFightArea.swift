// The area every fighter has: a sphere round the place where it began to fight.
// See docs/skyrim/combat/combat-area.md.

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

nonisolated struct CombatFightArea: Equatable, Sendable {
    static let radius: Float = 4096
    static let attackedRadius: Float = 8192
    /// A fighter attacked within this time has the larger area.
    static let attackedSeconds: Float = 1000
    /// One attacked within this time moves the centre to itself.
    static let recentSeconds: Float = 1
    static let checkSeconds: Float = 1
    static let facingLimit: Float = 30 * .pi / 180
    /// A target that faces the fighter moves the centre from this near: straight at it, and at
    /// the limit of its facing.
    static let facingDistances = (straight: Float(4096), atLimit: Float(1024))

    private(set) var centre: SIMD3<Float>
    private(set) var secondsSinceAttacked = Float.infinity
    private var untilCheck = checkSeconds
    private var lastHealth: Float = 0
    private var isOff = false
    var flies = false
    /// The fighter walks back in.
    var goesBack = false

    init(centre: SIMD3<Float>) {
        self.centre = centre
    }

    var sphere: CombatSphere {
        let radius = secondsSinceAttacked <= Self.attackedSeconds ? Self.attackedRadius
            : Self.radius
        return CombatSphere(centre: centre, radius: flies ? 2 * radius : radius)
    }

    /// Every loss of health counts as an attack: a blow, a spell, and each tick of one.
    mutating func note(health: Float) {
        if health < lastHealth, health > 0 {
            secondsSinceAttacked = 0
        }
        lastHealth = health
    }

    /// A flight switches the area off. It starts again where the fighter then stands.
    mutating func setActive(_ isActive: Bool, feet: SIMD3<Float>) {
        if isActive, isOff {
            centre = feet
        }
        isOff = !isActive
    }

    /// One step of a fighter at `feet`. `facesIt` tells whether a target looks at it from near.
    mutating func advance(
        by seconds: Float, feet: SIMD3<Float>, targetHeight: Float, facesIt: () -> Bool
    ) {
        secondsSinceAttacked += seconds
        untilCheck -= seconds
        guard untilCheck <= 0 else { return }
        untilCheck = Self.checkSeconds
        if secondsSinceAttacked <= Self.recentSeconds || facesIt() {
            centre = feet
        }
        if flies {
            centre.z = targetHeight
        }
    }

    /// Whether a target that looks `angle` radians past the fighter, `distance` away, moves
    /// the centre.
    static func faces(angle: Float, distance: Float, radii: Float) -> Bool {
        guard abs(angle) <= facingLimit else { return false }
        let share = abs(angle) / facingLimit
        let limits = facingDistances
        return distance <= limits.straight + (limits.atLimit - limits.straight) * share + radii
    }
}

nonisolated extension CombatSphere {
    /// `goal`, or where the line from `start` leaves the sphere. A line that never crosses it
    /// gives the start.
    func pulled(_ goal: SIMD3<Float>, from start: SIMD3<Float>) -> SIMD3<Float> {
        guard !holds(goal) else { return goal }
        let way = goal - start
        let offset = start - centre
        // The far crossing of the line and the sphere, from the quadratic formula.
        let square = simd_length_squared(way)
        let along = simd_dot(offset, way)
        let beyond = simd_length_squared(offset) - radius * radius
        let root = along * along - square * beyond
        guard square > 0, root >= 0 else { return start }
        let share = (root.squareRoot() - along) / square
        return (0 ... 1).contains(share) ? start + way * share : start
    }
}

extension CombatLoopRuntime {
    /// The area `key` fights in: its package's when that counts, else the one round the place
    /// its fight began. Nil while it flees, and for the player.
    func areaSphere(of key: ReferenceKey) -> CombatSphere? {
        guard machines[key]?.phase != .fleeing else { return nil }
        if let held = holdAreas[key]?.sphere {
            return CombatSphere(centre: held.centre, radius: held.radius)
        }
        return fightAreas[key]?.sphere
    }

    /// The ground that the paths of a fighter keep to.
    func pathArea(of actor: CombatActorObservation) -> CombatWalk.Zone? {
        areaSphere(of: actor.key).map {
            .init(
                centre: $0.centre, radius: $0.radius + actor.capsule.radius * actor.scale, cost: 0
            )
        }
    }
}

extension CombatLoopRuntime.AreaHolding {
    /// One step of the area every fighter has. An area that was off while its fighter fled
    /// starts again where the fighter stands.
    func advanceFightArea(
        of actor: CombatActorObservation, against target: MeleeTarget, world: any CombatLoopWorld
    ) {
        guard let machine = owner.machines[actor.key], machine.isEngaged else {
            owner.fightAreas[actor.key] = nil
            return
        }
        var area = owner.fightAreas[actor.key] ?? CombatFightArea(centre: actor.feet)
        area.setActive(machine.phase != .fleeing, feet: actor.feet)
        area.flies = world.combatFlies(actor.key)
        area.note(health: world.combatHealthFraction(of: actor.key))
        area.advance(
            by: CombatLoopRuntime.fixedStepSeconds, feet: actor.feet, targetHeight: target.feet.z,
            facesIt: { faces(actor, target, world: world) }
        )
        owner.fightAreas[actor.key] = area
    }

    private func faces(
        _ actor: CombatActorObservation, _ target: MeleeTarget, world: any CombatLoopWorld
    ) -> Bool {
        let player = world.combatPlayer
        let yaw = target.key == player.key ? player.facing
            : world.combatActor(key: target.key)?.yaw
        guard let yaw else { return false }
        let way = actor.feet - target.feet
        let angle = remainder(atan2f(way.y, way.x) - yaw, 2 * .pi)
        return CombatFightArea.faces(
            angle: angle, distance: simd_length(way),
            radii: world.combatBodyRadius(of: actor.key) + world.combatBodyRadius(of: target.key)
        )
    }

    /// True while `actor` runs back into the area round the place its fight began.
    func runsBack(_ actor: CombatActorObservation, world: any CombatLoopWorld) -> Bool {
        guard
            owner.holdAreas[actor.key]?.sphere == nil, var area = owner.fightAreas[actor.key]
        else { return false }
        defer { owner.fightAreas[actor.key] = area }
        guard !area.sphere.holds(actor.feet) else {
            if area.goesBack {
                world.stopCombatMovement(of: actor.key)
                area.goesBack = false
            }
            return false
        }
        if !area.goesBack || world.combatPathPoint(of: actor.key) == nil {
            area.goesBack = world.moveCombatActor(actor.key, to: area.centre, pace: .run)
        }
        return area.goesBack
    }
}
