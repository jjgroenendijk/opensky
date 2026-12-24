// What the approach rule reads about one fight: the group on the target and how both sides
// move. See docs/skyrim/combat/approach.md.

import OpenSkyCombatInterface
import OpenSkyFormatsESM
import OpenSkyPhysics
import simd

extension CombatLoopRuntime.BehaviorInputReads {
    func fillApproachInputs(
        _ inputs: inout CombatBehaviorInputs,
        of fight: (actor: CombatActorObservation, target: MeleeTarget),
        world: any CombatLoopWorld
    ) {
        let (actor, target) = fight
        let player = world.combatPlayer
        let now = owner.stepSeconds
        let known = owner.groupFighters[actor.key]
        let fighter = CombatGroupFighter(
            feet: actor.feet, reach: inputs.reach,
            seenAt: inputs.awareness.isDetected ? now : known?.seenAt
        )
        owner.groupFighters[actor.key] = fighter
        if
            fighter.counts(against: player.feet, now: now)
            != (known?.counts(against: player.feet, now: now) ?? false)
        {
            owner.playerGroup = nil
        }
        inputs.groupSize = groupSize(on: target, player: player.key)
        CombatLoopRuntime.BehaviorStrikes(owner: owner).track(MeleeTarget(
            key: actor.key, feet: actor.feet, capsule: actor.capsule
        ))
        inputs.actorVelocity = owner.archers.targetTracks[actor.key]?.velocity ?? .zero
        // The speeds only place the target's retreat on the pace scale.
        let away = target.feet - actor.feet
        guard
            simd_dot(
                SIMD2(inputs.targetVelocity.x, inputs.targetVelocity.y), SIMD2(away.x, away.y)
            ) > 0
        else { return }
        inputs.walkRunSpeeds = world.combatWalkRunSpeeds(of: actor.key)?.scaled(by: actor.scale)
    }

    /// Where an archer stands, led by the better set it would hold.
    func archerRange(
        of actor: CombatActorObservation, against target: MeleeTarget
    ) -> NPCArcheryRange {
        let style = owner.styleTuning(of: actor.key) ?? .neutral
        var range = NPCArcheryRange(style: style, radius: actor.capsule.radius * actor.scale)
        if let sets = owner.weaponChoices[actor.key]?.sets {
            range.follow(
                sets, distance: simd_distance(actor.feet, target.feet),
                distanceSoon: owner.archers.distanceSoon(
                    from: (actor.key, actor.feet), to: (target.key, target.feet)
                ), style: style
            )
        }
        return range
    }

    /// The fighters whose number makes a style hold back. Only a fight against the player
    /// counts one.
    private func groupSize(on target: MeleeTarget, player: ReferenceKey) -> Int {
        guard target.key == player else { return 1 }
        let now = owner.stepSeconds
        if let kept = owner.playerGroup, kept.step == now, kept.feet == target.feet {
            return kept.size
        }
        let size = owner.groupFighters.count(where: { key, fighter in
            // The machine is a large value, so the cheap tests come first.
            owner.targets[key] == player
                && fighter.counts(against: target.feet, now: owner.stepSeconds)
                && owner.behaviors[key]?.isEngaged == true
        })
        owner.playerGroup = CombatPlayerGroup(step: now, feet: target.feet, size: size)
        return size
    }
}

extension CombatLoopRuntime {
    /// Runs a change to a machine that starts and ends no fight.
    func keepingPlayerGroup(_ change: () -> Void) {
        let group = playerGroup
        change()
        playerGroup = group
    }
}

/// How many fighters press the player, counted once for all of them.
nonisolated struct CombatPlayerGroup: Equatable, Sendable {
    let step: Double
    /// Where the player stood when they were counted.
    let feet: SIMD3<Float>
    let size: Int
}

/// When a fighter last saw its target, and from where it can strike.
nonisolated struct CombatGroupFighter: Equatable, Sendable {
    /// Program defaults of the game (docs/skyrim/combat/approach.md).
    static let seenSeconds: Double = 5
    static let extraRange: Float = 512

    var feet: SIMD3<Float>
    var reach: Float
    /// Nil until it saw the target.
    var seenAt: Double?

    /// It saw the target lately and is near enough to strike soon.
    func counts(against target: SIMD3<Float>, now: Double) -> Bool {
        guard let seenAt, now - seenAt <= Self.seenSeconds else { return false }
        return simd_distance(feet, target) <= reach + Self.extraRange
    }
}
