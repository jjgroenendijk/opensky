// The movement actions an actor performs in one step. The idle records pick their graph events
// (docs/skyrim/animation/locomotion-graph.md#when-each-action-is-performed).

import OpenSkyBehavior
import OpenSkyWorldInterface

extension ActorGraphCoordinator {
    /// Queues the events of this step's actions, after the step wrote its variables.
    func performActions(of entry: Running, _ candidate: ActorGraphCandidate) {
        let old = entry.footing
        let footing = candidate.footing ?? ActorFooting()
        entry.footing = footing
        let facts = LocomotionActionFacts(
            isSwimming: footing.isSwimming, isSneaking: entry.wasSneaking,
            isSprinting: entry.shown.isSprinting
        )
        for action in [entry.actionAfterStop].compactMap(\.self) + entry.pendingActions {
            entry.queue(world?.locomotionEvent(action, of: candidate.key, facts: facts))
            entry.noteTry(of: action)
        }
        entry.pendingActions = []
        entry.actionAfterStop = nil
        if let held = entry.pendingHold, entry.instance.declaresEvent(named: held) {
            entry.queue(held)
        }
        entry.pendingHold = nil
        guard candidate.footing != nil else { return }
        if footing.isSwimming != old.isSwimming {
            entry.queue(world?.locomotionEvent(.swimStateChange, of: candidate.key, facts: facts))
        }
        // A paired clip places the actor, so the game refuses the fall and the landing.
        guard !entry.isSynced, let action = footing.groundAction(after: old) else { return }
        if action == .land {
            entry.instance.setVariable(
                .real(old.verticalVelocity), named: ActorGraphNames.velocityZ
            )
        }
        entry.queue(world?.locomotionEvent(action, of: candidate.key, facts: facts))
    }
}

extension ActorGraphCoordinator.Running {
    fileprivate func queue(_ event: String?) {
        if let event {
            pendingEvents.append(event)
        }
    }

    /// The action's sync variable follows every try, accepted or refused.
    fileprivate func noteTry(of action: LocomotionAction) {
        if let sync = action.sync {
            instance.setVariable(.int(Int32(sync.value)), named: sync.name)
        }
    }
}
