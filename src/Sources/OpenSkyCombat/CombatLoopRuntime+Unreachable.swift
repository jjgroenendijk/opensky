// A target no path reaches: a failed advance marks it, weapons and spells that do not strike
// past the mark count as out of range, and a path test clears it.
// See docs/skyrim/ai/navigation-off-mesh.md#combat-paths.

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

/// The mark one fighter's failed advance put on its target.
nonisolated struct CombatUnreachableMark: Equatable, Sendable {
    /// A path to the target is tested this often while the mark is set.
    static let testSeconds: Float = 3
    /// The share of its reach at which an advance, and an item the mark is held against, stand.
    static let closeShare: Float = 0.75

    let target: ReferenceKey
    /// The failed advance's inner radius plus `closeShare` of its weapon's reach. The game adds
    /// the sizes of both bodies here and to each reach it compares, so both sides leave them out.
    var distance: Float
    var untilTest: Float = testSeconds

    /// Whether a weapon or spell that works from `minimum` to `reach` is out of range past
    /// a mark at `distance`. One that works only at or past the mark stays in.
    static func isOutOfRange(minimum: Float = 0, reach: Float, distance: Float) -> Bool {
        closeShare * reach <= distance && minimum < distance
    }

    /// One step. True when the path test is due.
    mutating func advance(by seconds: Float) -> Bool {
        untilTest -= seconds
        guard untilTest <= 0 else { return false }
        untilTest = Self.testSeconds
        return true
    }

    /// A path that ends within the two bodies' radii of the target reaches it.
    static func isReached(_ target: SIMD3<Float>, by end: SIMD3<Float>, radii: Float) -> Bool {
        simd_distance(end, target) <= radii
    }
}

nonisolated enum CombatPathTolerance {
    /// A path may always end this far from the wanted point.
    static let least: Float = 64

    static func distance(radius: Float) -> Float {
        max(radius, least)
    }
}

extension CombatLoopRuntime {
    /// How far a weapon of `key` must strike past, or nil while a path reaches `target`.
    func unreachableDistance(of key: ReferenceKey, toward target: ReferenceKey) -> Float? {
        guard let mark = unreachables[key], mark.target == target else { return nil }
        return mark.distance
    }

    /// The mover took or refused `key`'s advance path.
    func noteAdvance(of key: ReferenceKey, reached: Bool) {
        keepingPlayerGroup { updateBehavior(of: key) { $0.noteAdvance(reached: reached) } }
    }

    func asksAdvancePath(of key: ReferenceKey) -> Bool {
        machines[key]?.machine.asksAdvancePath(
            isMarked: unreachables[key] != nil,
            standsOnNavmesh: world?.combatStandsOnNavmesh(key) ?? true
        ) ?? true
    }

    func skipAdvance(of key: ReferenceKey) {
        keepingPlayerGroup { updateBehavior(of: key) { $0.skipAdvance() } }
    }
}

extension CombatLoopRuntime.BehaviorStrikes {
    func fillPathInputs(
        _ inputs: inout CombatBehaviorInputs, of key: ReferenceKey, toward target: ReferenceKey,
        world: any CombatLoopWorld
    ) {
        inputs.pathPoint = world.combatPathPoint(of: key)
        inputs.unreachableDistance = owner.unreachableDistance(of: key, toward: target)
    }

    /// Marks the target of a failed advance, and tests the path to a marked one.
    func markReach(
        of fight: (actor: CombatActorObservation, target: MeleeTarget),
        failedAdvance: Float?, world: any CombatLoopWorld
    ) {
        let (actor, target) = fight
        var kept = owner.unreachables[actor.key].flatMap { $0.target == target.key ? $0 : nil }
        if let failedAdvance {
            kept = kept ?? CombatUnreachableMark(target: target.key, distance: failedAdvance)
            kept?.distance = failedAdvance
        }
        guard var mark = kept else {
            owner.unreachables[actor.key] = nil
            return
        }
        let isDue = mark.advance(by: CombatLoopRuntime.fixedStepSeconds)
        if isDue, let end = world.combatPathEnd(of: actor.key, to: target.feet) {
            let radii = actor.capsule.radius * actor.scale + target.capsule.radius
            if CombatUnreachableMark.isReached(target.feet, by: end, radii: radii) {
                owner.unreachables[actor.key] = nil
                return
            }
        }
        owner.unreachables[actor.key] = mark
    }
}
