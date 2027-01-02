// Chooses an idle for an actor from a marker, a furniture, or a tree, and starts kill moves.

import OpenSkyBehavior
import OpenSkyConditions
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyRuntimeState
import OpenSkyWorldInterface
import simd

extension IdleCoordinator {
    /// Chooses idles and starts kill moves.
    struct Selection {
        let owner: IdleCoordinator
    }
}

extension IdleCoordinator.Selection {
    static func selector(
        _ owner: IdleCoordinator,
        for actor: ReferenceKey,
        target: ReferenceKey?,
        adjust: ((inout ConditionContext) -> Void)?
    ) -> IdleSelector {
        var base: ConditionContext?
        let check: IdleSelector.Check = { [weak owner] idle in
            var context = base ?? owner?.conditionContext(for: actor) ?? ConditionContext()
            if base == nil, let target {
                context.target = target
            }
            if base == nil {
                adjust?(&context)
            }
            base = context
            context.functions = owner?.conditionFunctions ?? .empty
            return IdleConditionChecks.firstFailingFunction(in: idle.conditions, context: context)
        }
        guard let store = owner.store else {
            return IdleSelector(children: { _ in [] }, check: check)
        }
        return IdleSelector(
            store: store, behavior: owner.world?.rootBehavior(of: actor), check: check
        )
    }

    /// Runs the marker's selection for `actor` and plays the winner.
    @discardableResult
    func select(at marker: IdleMarkerPlacement, for actor: ReferenceKey, now: Float) -> IdleReport {
        guard let store = owner.store else {
            return owner.failed(actor, source: marker.marker.record.editorID ?? "", "no game data")
        }
        var session = owner.sessions[actor] ?? IdleCoordinator.Session()
        let selection = owner.selector(for: actor).select(
            entries: store.idles(of: marker.marker),
            order: (IdleCore.selectionOrder(of: marker.marker.record), session.nextEntry),
            played: IdleCore.isDoOnce(marker.marker.record) ? session.played : [],
            random: owner.random
        )
        if let entry = selection.chosenEntry {
            session.nextEntry = entry + 1
        }
        if let chosen = selection.chosen {
            session.played.insert(chosen.id)
        }
        owner.sessions[actor] = session
        return owner.play(
            selection, on: actor, source: marker.marker.record.editorID ?? "marker",
            timer: marker.marker.record.idleTimer, now: now
        )
    }

    /// Plays the paired idle the tree under `action` picks, with `ShouldAttackKill` read
    /// as `kills`. False when an unpaired attack idle wins or no idle passes.
    func startKillMove(
        _ action: String, attacker: ReferenceKey, target: ReferenceKey, kills: Bool
    ) -> Bool {
        guard
            let store = owner.store, attacker != target,
            let now = owner.world?.idleAnimationTime
        else {
            return false
        }
        let roots = store.roots(underAction: action)
        guard !roots.isEmpty else { return false }
        let selection = owner.selector(for: attacker, target: target) { context in
            context[resolution: AttackKillResolution.self] = IdleConditionChecks.attack(
                attacker: attacker, target: target, kills: kills
            )
        }.select(roots: roots)
        guard
            let chosen = selection.chosen,
            let event = chosen.record.animationEvent,
            PairedAnimationCore.isPaired(event: event)
        else {
            owner.lastKillMoveMiss = KillMoveMiss(
                attacker: attacker, target: target, action: action, kills: kills,
                trace: selection.trace
            )
            return false
        }
        var play = PairedAnimationPlay(
            lead: attacker, partner: target, idle: chosen.record.editorID ?? chosen.id.description,
            event: event, start: now
        )
        play.idleID = chosen.id
        IdleCoordinator.PairedStart(owner: owner).fire(play, trace: selection.trace)
        return owner.pairedAnimation(of: attacker) != nil
    }
}

extension IdleCoordinator {
    /// An actor that runs its own graph rolls there; one without plays a rolled variant.
    func planVariant(for actor: ReferenceKey) -> Int {
        let runsGraph = world?.runsOwnGraph(actor) == true
        return runsGraph || actor == .player ? 0 : random(IdlePlanKey.variants)
    }

    /// The plan of `idle` from where the actor's graph is, with the clips of its own project.
    func planKey(
        _ idle: ResolvedRecord<IdleAnimation>, for actor: ReferenceKey, variant: Int,
        variables: [String: Float] = [:]
    ) -> IdlePlanKey {
        IdlePlanKey(
            idle, from: positions[actor], variant: variant, variables: variables,
            animationProject: world?.animationProject(of: actor)
        )
    }

    /// A held idle that started before the actor's graph ran goes to the graph once it
    /// runs, so the graph enters the idle's state and takes later events there.
    func handToGraph(_ playing: inout Playing, on actor: ReferenceKey) {
        guard
            playing.canHandOver, actor != .player,
            let event = playing.graphEvent, world?.runsOwnGraph(actor) == true,
            world?.raiseIdleEvent(event, state: nil, on: actor) == true
        else { return }
        actorPlayback(actor)?.endOverride()
        playing.throughGraph = true
    }

    /// The actor turns to the marker's facing before its first idle there.
    func faces(_ marker: IdleMarkerPlacement, actor: ReferenceKey) -> Bool {
        let remaining = world?.turnActor(
            actor, toHeading: marker.heading, within: IdleCore.facingTolerance
        )
        if let remaining, abs(remaining) > IdleCore.facingTolerance {
            return false
        }
        sessions[actor]?.faced = true
        return true
    }
}
