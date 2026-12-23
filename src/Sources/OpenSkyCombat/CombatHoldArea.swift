// The area a HoldPosition package keeps a fighter in: a walk out of it ends at its edge,
// and a fighter outside goes back (docs/skyrim/ai/hold-and-watch-procedures.md#holdposition).

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import simd

nonisolated struct CombatHoldArea: Equatable, Sendable {
    static let smallestRadius: Float = 256
    static let readSeconds: Float = 0.25
    static let testSeconds: Float = 1
    /// A fighter whose weapons and spells all reach less far than this is not held.
    static let shortestRange: Float = 1024

    /// What the package said at the last read. The centre is the last one that counted.
    private(set) var place: CombatHoldPlace?
    private(set) var isOff = false
    var goesBack = false
    private var isGone = false
    private var centre: SIMD3<Float>?
    private var untilRead: Float = 0
    private var untilTest: Float = 0
    /// The last goal that was moved, and where it went.
    private var moved: (asked: SIMD3<Float>, given: SIMD3<Float>)?

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.place == rhs.place && lhs.isOff == rhs.isOff && lhs.goesBack == rhs.goesBack
            && lhs.centre == rhs.centre
    }

    /// The sphere that counts now.
    var sphere: (centre: SIMD3<Float>, radius: Float)? {
        guard !isOff, let place, let centre else { return nil }
        return (centre, max(place.radius, Self.smallestRadius))
    }

    /// The centre follows the reference of the place, but not when that is the fighter's
    /// own `target`. An area that was switched off stays off until the package gives another.
    mutating func advance(
        by seconds: Float, target: ReferenceKey, read: () -> CombatHoldPlace?,
        counts: () -> Bool
    ) {
        untilRead -= seconds
        if untilRead <= 0 {
            untilRead = Self.readSeconds
            take(read(), target: target)
        }
        guard place != nil, !isOff else { return }
        untilTest -= seconds
        guard untilTest <= 0 else { return }
        untilTest = Self.testSeconds
        if isGone || !counts() {
            switchOff()
        }
    }

    private mutating func take(_ next: CombatHoldPlace?, target: ReferenceKey) {
        guard let next else {
            self = Self()
            untilRead = Self.readSeconds
            return
        }
        if next.package != place?.package {
            self = Self()
            untilRead = Self.readSeconds
            centre = next.centre
        } else if next.reference != target {
            centre = next.centre ?? centre
        }
        isGone = next.centre == nil
        place = next
    }

    mutating func switchOff() {
        isOff = true
        goesBack = false
    }

    /// True for a fighter at `feet` that must go back.
    func isOutside(_ feet: SIMD3<Float>) -> Bool {
        guard let sphere, let place else { return false }
        return simd_distance(feet, sphere.centre) >= sphere.radius + place.actorRadius
    }

    /// Where a walk from `feet` to `goal` ends: the goal, or the edge of the sphere on the
    /// way there. Nil when the way does not cross the sphere, so the fighter stays.
    mutating func heldGoal(_ goal: SIMD3<Float>, from feet: SIMD3<Float>) -> SIMD3<Float>? {
        guard let sphere, simd_distance(goal, sphere.centre) > sphere.radius else {
            moved = nil
            return goal
        }
        let way = goal - feet
        let offset = feet - sphere.centre
        // The far crossing of the line and the sphere, from the quadratic formula.
        let square = simd_length_squared(way)
        let along = simd_dot(offset, way)
        let beyond = simd_length_squared(offset) - sphere.radius * sphere.radius
        let root = along * along - square * beyond
        guard square > 0, root >= 0 else { return nil }
        let share = (root.squareRoot() - along) / square
        guard (0 ... 1).contains(share) else { return nil }
        let edge = feet + way * share
        moved = (goal, edge)
        return edge
    }

    /// Where the walk to `goal` went when it was asked for.
    func walkGoal(for goal: SIMD3<Float>) -> SIMD3<Float> {
        moved.flatMap { $0.asked == goal ? $0.given : nil } ?? goal
    }
}

extension CombatLoopRuntime {
    /// Holds each fighter in the area its package gives it.
    struct AreaHolding {
        let owner: CombatLoopRuntime

        func advance(
            _ actor: CombatActorObservation, target: ReferenceKey, world: any CombatLoopWorld
        ) {
            guard owner.behaviors[actor.key]?.isEngaged == true else { return }
            var area = owner.holdAreas[actor.key] ?? CombatHoldArea()
            area.advance(
                by: CombatLoopRuntime.fixedStepSeconds, target: target,
                read: { world.combatHoldPlace(of: actor.key) },
                counts: {
                    owner.behaviors[actor.key]?.phase != .fleeing
                        && longestRange(of: actor, world: world) >= CombatHoldArea.shortestRange
                }
            )
            owner.holdAreas[actor.key] = area
        }

        /// The farthest a usable weapon or spell of `actor` reaches.
        private func longestRange(
            of actor: CombatActorObservation, world: any CombatLoopWorld
        ) -> Float {
            let style = owner.styleTuning(of: actor.key) ?? .neutral
            let weapons = world.combatCarriedWeapons(of: actor.key)
                .filter { !$0.flags.contains(.notUsedInNormalCombat) }
                .map {
                    CombatLoopRuntime.WeaponReadiness(owner: owner)
                        .weaponOption($0, of: actor, style: style).reach
                }
            let spells = world.combatCasting(of: actor.key).options.map(\.range)
            return (weapons + spells).max() ?? 0
        }

        /// True while `actor` walks back into its area, so its machine does not steer it. The
        /// test comes with the next movement, so it breaks off no walk.
        func goesBack(
            _ actor: CombatActorObservation, movesNext: Bool, world: any CombatLoopWorld
        ) -> Bool {
            guard var area = owner.holdAreas[actor.key], let sphere = area.sphere else {
                return false
            }
            defer { owner.holdAreas[actor.key] = area }
            let isWalking = world.combatPathPoint(of: actor.key) != nil
            if area.goesBack, isWalking {
                guard simd_distance(actor.feet, sphere.centre) < sphere.radius else { return true }
                world.stopCombatMovement(of: actor.key)
            }
            area.goesBack = false
            guard area.isOutside(actor.feet), movesNext || !isWalking else { return false }
            area.goesBack = world.moveCombatActor(actor.key, to: sphere.centre)
            if !area.goesBack {
                area.switchOff()
            }
            return area.goesBack
        }

        /// The point a walk to `goal` may go to, or nil when the fighter stays where it is.
        func goal(
            _ goal: SIMD3<Float>, of key: ReferenceKey, world: any CombatLoopWorld
        ) -> SIMD3<Float>? {
            guard
                owner.holdAreas[key]?.sphere != nil, let feet = world.combatActor(key: key)?.feet
            else { return goal }
            return owner.holdAreas[key]?.heldGoal(goal, from: feet)
        }
    }
}
