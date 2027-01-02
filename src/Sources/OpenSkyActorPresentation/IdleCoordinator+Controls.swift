// The Idles section's controls over the idle coordinator.

public import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldConditionFunctions
public import OpenSkyWorldInterface

extension IdleCoordinator {
    public func idleSnapshot(for actor: ReferenceKey?) -> IdleControlSnapshot {
        guard let store, world?.idleReferencePlacements() != nil else { return .unavailable }
        let holders = Dictionary(
            sessions.compactMap { key, session in session.marker.map { ($0.reference, key) } },
            uniquingKeysWith: min
        )
        return IdleControlSnapshot(
            isAvailable: true,
            markers: store.markerReadouts(markers, holders: holders),
            idlingActorCount: sessions.values.count { $0.arrived },
            report: actor.flatMap { reports[$0] }
        )
    }

    /// True while `actor` has claimed an idle marker, walking to it or playing there.
    public func holdsMarker(_ actor: ReferenceKey) -> Bool {
        sessions[actor]?.marker != nil
    }

    /// The event of every passing idle under `action`, depth first, with the root travel it
    /// starts: its clips blended by `variables` when there are some, else its first clip's.
    /// A travel is nil while the plan loads, or when the clip has none.
    public func actionClips(
        _ action: String, for actor: ReferenceKey, target: ReferenceKey?,
        variables: [String: Float]
    ) -> [(event: String, travel: IdleClipTravel?)] {
        guard let store else { return [] }
        let roots = store.roots(underAction: action)
        return selector(for: actor, target: target).passing(roots: roots).compactMap { picked in
            guard let event = picked.record.animationEvent else { return nil }
            let key = planKey(
                store.withTreeFile(picked), for: actor, variant: planVariant(for: actor),
                variables: variables
            )
            let plan = plans?.plan(for: key).plan
            return (event, plan?.blendedTravel ?? plan?.rootMotion.map(IdleClipTravel.init))
        }
    }

    /// The event and clip travel of every passing idle under `action` whose clips move the
    /// root, nil while a plan still loads (docs/skyrim/ai/static-pathing-patrols.md).
    /// `motion` replaces the actor's own facts while the conditions run.
    public func loadedActionClips(
        _ action: String, for actor: ReferenceKey, motion: ReferenceMotionFacts?
    ) -> [(event: String, travel: IdleClipTravel)]? {
        guard let store, let plans else { return [] }
        var clips: [(event: String, travel: IdleClipTravel)] = []
        let walk = selector(for: actor, target: nil) { context in
            if let motion {
                context.motion = context.motion.replacing(actor, with: motion)
            }
        }
        for picked in walk.passing(roots: store.roots(underAction: action)) {
            guard let event = picked.record.animationEvent else { continue }
            let key = planKey(
                store.withTreeFile(picked), for: actor, variant: planVariant(for: actor)
            )
            let state = plans.plan(for: key)
            guard state.plan != nil || state.failure != nil else { return nil }
            let plan = state.plan
            if let travel = plan?.blendedTravel ?? plan?.rootMotion.map(IdleClipTravel.init) {
                clips.append((event, travel))
            }
        }
        return clips
    }

    /// The graph event of the idle that the tree of `action` picks for `actor`.
    public func actionEvent(
        _ action: String, for actor: ReferenceKey,
        adjusting: ((inout ConditionContext) -> Void)? = nil
    ) -> String? {
        guard let store else { return nil }
        return selector(for: actor, target: nil, adjust: adjusting)
            .select(roots: store.roots(underAction: action)).chosen?.record.animationEvent
    }

    /// Plays the idle that the tree of `action` picks for `actor`, with `target` as its Target.
    @discardableResult
    public func fireAction(
        _ action: String, on actor: ReferenceKey, target: ReferenceKey?
    ) -> IdleReport? {
        guard let store, let now = world?.idleAnimationTime else { return nil }
        let selection = selector(for: actor, target: target)
            .select(roots: store.roots(underAction: action))
        guard selection.chosen != nil else { return nil }
        return play(selection, on: actor, source: "action", now: now)
    }

    /// Plays `idle` on `actor`. With a `target`, the idle tree tests it as the Target, and
    /// a paired idle plays the target's half too (`firePaired`).
    @discardableResult
    public func fireIdle(
        _ idle: ResolvedFormID,
        on actor: ReferenceKey,
        target: ReferenceKey? = nil,
        ignoringConditions: Bool
    ) -> IdleReport? {
        guard let store, let record = store.idles.record(idle) else { return nil }
        guard let now = world?.idleAnimationTime else {
            return failed(actor, source: "fired", "no renderer")
        }
        var selection = selector(for: actor, target: target).select(roots: [record])
        if ignoringConditions, selection.chosen == nil {
            selection = IdleSelection(chosen: record, trace: selection.trace, chosenEntry: nil)
        }
        if
            let target, target != actor, let chosen = selection.chosen,
            let event = chosen.record.animationEvent, PairedAnimationCore.isPaired(event: event)
        {
            var play = PairedAnimationPlay(
                lead: actor, partner: target, idle: chosen.record.editorID ?? chosen.id.description,
                event: event, start: now
            )
            play.idleID = chosen.id
            return PairedStart(owner: self).fire(play, trace: selection.trace)
        }
        let report = play(selection, on: actor, source: "fired", now: now)
        if let target, let chosen = selection.chosen {
            sessions[actor]?.savedPlay = SavedIdlePlay(idle: chosen.id, target: target)
        }
        // A dependent takes the same event from wherever its own graph is.
        guard let chosen = selection.chosen else { return report }
        for dependent in withDependents(actor).dropFirst() {
            play(
                IdleSelection(chosen: chosen, trace: [], chosenEntry: nil),
                on: dependent, source: "dependent", now: now
            )
        }
        return report
    }
}

extension IdleStore {
    /// One readout per placed marker, with its idles and the actor that holds it.
    func markerReadouts(
        _ markers: [IdleMarkerPlacement], holders: [ReferenceKey: ReferenceKey]
    ) -> [IdleMarkerReadout] {
        markers.map { placement in
            let idles = idles(of: placement.marker)
            let record = placement.marker.record
            return IdleMarkerReadout(
                editorID: record.editorID ?? placement.marker.id.description,
                idles: idles.map { $0.record.editorID ?? $0.id.description },
                claimedBy: holders[placement.reference]
            )
        }
    }
}
