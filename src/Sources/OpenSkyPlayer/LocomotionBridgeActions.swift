// The actions one step performs, and the graph events their idles pick
// (docs/skyrim/animation/locomotion-graph.md#when-each-action-is-performed).

import OpenSkyBehavior
import OpenSkyCombatInterface
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd

/// A jump whose idle passed, until the graph answers.
nonisolated struct WantedJump {
    var impulse: Float
    var event: String?
    var isSwimmer: Bool
}

nonisolated extension LocomotionBridge {
    /// How far to the side a sprint may point.
    private static let sprintSideLimit: Float = 0.5

    /// The input and the actor allow a sprint. An attack only keeps one from starting.
    var wantsSprint: Bool {
        guard
            isSprintSwitchedOn, isSprintAllowed, isRunAllowed, !isFallingFast,
            intent.moveForward > 0,
            abs(intent.moveRight) < Self.sprintSideLimit else { return false }
        return wasSprinting || graph?.isSet(CombatGraphNames.isAttacking) != true
    }

    /// A sprint whose conditions fail turns the switch off.
    func dropFailedSprint() {
        if !wantsSprint {
            isSprintSwitchedOn = false
        }
    }

    /// Whether the graph took the jump's event in the update that just ran. The player's jump
    /// out of the water counts either way.
    func isAccepted(_ jump: WantedJump) -> Bool {
        guard !jump.isSwimmer, let graph, let event = jump.event else { return true }
        return graph.handledEvent(named: event) != false
    }

    /// A sneaking player can sprint too, which a perk turns into a roll.
    func sprints(at gait: LocomotionGait) -> Bool {
        gait == .sprint || (gait == .sneak && forcedGait == nil && wantsSprint)
    }

    /// The graph event of `action`, or nil when its idles refuse it.
    func event(for action: LocomotionAction, facts: LocomotionActionFacts) -> String? {
        guard let pickEvent else { return facts.plainEvent(for: action) }
        return MainActor.assumeIsolated { pickEvent(action, facts) }
    }

    func facts(
        swimming: Bool, gait: LocomotionGait, state: LocomotionStepState
    ) -> LocomotionActionFacts {
        let travel = status.horizontalVelocity
        return LocomotionActionFacts(
            isSwimming: swimming, isSneaking: wasSneaking, isSprinting: gait == .sprint,
            motion: isPlayerGraph ? nil : ReferenceMotionFacts(
                position: state.feetPosition,
                rotation: SIMD3(0, 0, .pi / 2 - state.yaw),
                velocity: SIMD3(travel.x, travel.y, state.verticalVelocity)
            )
        )
    }

    /// Tells the graphs that the rider's mount started or stopped.
    func raiseMove(_ starts: Bool) {
        write(.int(starts ? 1 : 0), to: LocomotionGraphNames.syncIdleLocomotion)
        raise(starts ? LocomotionGraphNames.moveStart : LocomotionGraphNames.moveStop)
    }

    /// Tries `action`. The sync variable is written after every try, accepted or refused.
    private func perform(_ action: LocomotionAction, facts: LocomotionActionFacts) {
        let picked = event(for: action, facts: facts)
        if let sync = action.sync, graph?.variable(named: sync.name) != nil {
            write(.int(Int32(sync.value)), to: sync.name)
        }
        if let picked {
            raise(picked)
        }
    }

    /// Performs the action of each change this step crossed, in a fixed order.
    func performActions(
        moving: Bool, gait: LocomotionGait, swimming: Bool, state: LocomotionStepState
    ) {
        let facts = facts(swimming: swimming, gait: gait, state: state)
        if let action = actionAfterStop {
            perform(action, facts: facts)
        }
        actionAfterStop = nil
        if moving != wasMoving {
            perform(moving ? .moveStart : .moveStop, facts: facts)
        }
        performHeading(facts: facts, state: state)
        let sprinting = sprints(at: gait)
        if sprinting != wasSprinting {
            wasSprinting = sprinting
            perform(sprinting ? .sprintStart : .sprintStop, facts: facts)
        }
        if isSneakingNow != wasSneaking {
            perform(.sneak, facts: facts)
        }
        if swimming != wasGraphSwimming {
            if !swimming, walksOnWater {
                perform(.waterWalkStart, facts: facts)
            }
            perform(.swimStateChange, facts: facts)
        }
        performGroundAction(facts: facts, state: state)
    }

    /// The turn and direction actions, and the event that holds or releases the blend of the
    /// movement directions.
    private func performHeading(facts: LocomotionActionFacts, state: LocomotionStepState) {
        let old = heading
        heading = MovementHeading(
            turnDelta: Self.turnRate(
                radians: previousYaw.map { Self.shortestAngle(from: $0, to: state.yaw) } ?? 0,
                seconds: state.dt
            ),
            direction: Self.graphDirection(of: groundVelocity, yaw: state.yaw)
        )
        for action in heading.actions(after: old) {
            perform(action, facts: facts)
        }
        for event in cyclicEvents where graph?.declaresEvent(named: event) == true {
            raise(event)
        }
    }

    /// The jump, or else the fall or the landing.
    private func performGroundAction(facts: LocomotionActionFacts, state: LocomotionStepState) {
        let old = footing
        footing = ActorFooting(
            isSwimming: facts.isSwimming, isInAir: !state.isGrounded && !facts.isSwimming,
            verticalVelocity: state.verticalVelocity
        )
        let jump = jumpEvent
        jumpEvent = nil
        // An idle that starts this step, or a paired clip that runs, places the player: the
        // game refuses the Jump, Fall, and Land actions then.
        guard !isSyncedThisStep else { return }
        if let jump {
            raise(jump)
            return
        }
        guard hasGroundSample, let action = footing.groundAction(after: old) else { return }
        if action == .land {
            write(.real(old.verticalVelocity), to: LocomotionGraphNames.velocityZ)
        }
        perform(action, facts: facts)
    }
}
