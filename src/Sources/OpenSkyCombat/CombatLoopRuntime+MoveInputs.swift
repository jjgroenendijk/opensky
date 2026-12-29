// What the runtime reads for the movement loop: the ranges the fighter moves by, how long it
// did not see its target, and the ally it may run to.
// See docs/skyrim/combat/movement.md#distances and
// docs/skyrim/combat/ranged-movement.md#find-an-attack-location.

import Foundation
import OpenSkyActorsInterface
import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

/// How long one fighter's sight and aim have been cut off.
nonisolated struct CombatSightClock: Equatable, Sendable {
    /// The aim line of a ranged fighter is tested this often.
    static let lineSeconds: Float = 0.25

    var unseenSeconds: Float = 0
    var blockedSeconds: Float = 0
    private var untilLine: Float = 0

    mutating func advance(by seconds: Float, sees: Bool, isLineClear: () -> Bool?) {
        unseenSeconds = sees ? 0 : unseenSeconds + seconds
        untilLine -= seconds
        guard untilLine <= 0 else { return }
        untilLine = Self.lineSeconds
        blockedSeconds = isLineClear() == false ? blockedSeconds + Self.lineSeconds : 0
    }
}

extension CombatLoopRuntime.BehaviorStrikes {
    /// What `key` aims a projectile with: the spell in its hand or its bow.
    func aimedWeapon(
        of key: ReferenceKey, world: any CombatLoopWorld
    ) -> CombatFireLine.Weapon? {
        if let cast = owner.machines[key]?.pendingCast, cast.purpose == .attack {
            return .spell(cast.spell)
        }
        let weapon = world.combatWeapon(of: key)
        return weapon.handType.isRanged ? .bow(weapon) : nil
    }
}

extension CombatLoopRuntime.BehaviorInputReads {
    /// The nearest and the farthest an ally may be, and how far the target of the group.
    static let allyDistances: ClosedRange<Float> = 256 ... 4096

    func fillMoveInputs(
        _ inputs: inout CombatBehaviorInputs,
        of fight: (actor: CombatActorObservation, target: MeleeTarget),
        world: any CombatLoopWorld
    ) {
        let (actor, target) = fight
        guard owner.styleTuning(of: actor.key) != nil else { return }
        inputs.moveDistances = moveDistances(of: actor, inputs: inputs)
        var moves = CombatMoveInputs()
        moves.actorHeight = actor.capsule.height * actor.scale
        moves.targetHeight = target.capsule.height
        moves.clipDrives = [GraphMotionDrive.animationDriven, GraphMotionDrive.allowRotation]
            .contains { world.combatActorVariable(named: $0, on: actor.key)?.boolValue == true }
        moves.movesSideways = world.combatMovesSideways(actor.key)
        moves.targetArea = owner.areaSphere(of: target.key)
        let best = owner.weaponChoices[actor.key]?.sets?.useNow.best ?? .infinity
        moves.holdsRangedItem = best.isFinite && best > CombatMoveDistances.rangedDistance
            && world.combatWeapon(of: actor.key).handType.isRanged
        let strikes = CombatLoopRuntime.BehaviorStrikes(owner: owner)
        var clock = owner.sightClocks[actor.key] ?? CombatSightClock()
        clock.advance(
            by: CombatLoopRuntime.fixedStepSeconds, sees: inputs.awareness.isDetected,
            isLineClear: {
                strikes.aimedWeapon(of: actor.key, world: world).map {
                    world.combatLineIsClear(strikes.fireLine(of: actor, at: target, weapon: $0))
                }
            }
        )
        owner.sightClocks[actor.key] = clock
        moves.unseenSeconds = clock.unseenSeconds
        moves.blockedSeconds = clock.blockedSeconds
        if clock.unseenSeconds > 0, inputs.distances.isRanged {
            moves.ally = ally(of: actor, against: target, within: inputs.distances, world: world)
        }
        inputs.moves = moves
    }

    /// The ranges of the set that guides the movement, with the radii added.
    private func moveDistances(
        of actor: CombatActorObservation, inputs: CombatBehaviorInputs
    ) -> CombatMoveDistances {
        let radii = inputs.bodyRadii > 0 ? inputs.bodyRadii : inputs.fighterRadii
        let style = owner.styleTuning(of: actor.key) ?? .neutral
        let preferred = NPCArcheryRange.preferredDistance(style: style)
        let sets = owner.weaponChoices[actor.key]?.sets
        let moving = sets?.moving(
            distance: inputs.distance, distanceSoon: inputs.distanceAhead, style: style
        )
        guard let sets, let moving, moving.maximum.isFinite else {
            guard let archery = inputs.archery else {
                return .melee(weaponReach: inputs.reach, radii: radii)
            }
            return CombatMoveDistances(
                reach: preferred + radii, greatest: archery.longest + radii, radii: radii,
                band: CombatRangedBand(low: archery.minimum, high: preferred + radii)
            )
        }
        var band: CombatRangedBand?
        if moving.maximum > CombatMoveDistances.rangedDistance {
            let isShorter = sets.ideal.maximum < sets.useNow.maximum
            band = CombatRangedBand(
                low: isShorter ? 0
                    : inputs.archery?.minimum ?? NPCArcheryRange.rangedMinimumRange + radii,
                high: preferred + radii
            )
        }
        return CombatMoveDistances(
            reach: min(moving.best, preferred) + radii, greatest: moving.maximum + radii,
            radii: radii, band: band
        )
    }

    /// The nearest member of the fighter's group it may run to.
    private func ally(
        of actor: CombatActorObservation, against target: MeleeTarget,
        within distances: CombatMoveDistances, world: any CombatLoopWorld
    ) -> SIMD3<Float>? {
        world.combatActors().filter { other in
            other.key != actor.key && !other.isDead
                && owner.targets[other.key] == target.key
                && owner.machines[other.key]?.isEngaged == true
                && Self.allyDistances.contains(simd_distance(other.feet, actor.feet))
                && simd_distance(other.feet, target.feet) <= distances.greatest
        }
        .min { simd_distance($0.feet, actor.feet) < simd_distance($1.feet, actor.feet) }?.feet
    }
}
