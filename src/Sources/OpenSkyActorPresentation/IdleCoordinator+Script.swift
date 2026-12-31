// Papyrus `PlayIdle`: the cases that refuse an idle at once, and what the call returns.
// See docs/skyrim/animation/idle-runtime.md#papyrus-playidle.

import Foundation
import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface

extension IdleCoordinator {
    /// `PlayIdle` and `PlayIdleWithTarget`: nil when the call returns true. The idle's
    /// own conditions count. A refused call changes nothing.
    public func playScriptedIdle(
        _ idle: ResolvedFormID, on actor: ReferenceKey, target: ReferenceKey?,
        isKnockedDown: Bool
    ) -> ScriptedIdleRefusal? {
        guard let store, let record = store.idles.record(idle) else { return .conditions }
        let presence = world?.idleActors().first { $0.key == actor }
        let facts = ScriptedIdleActor(
            isLoaded: presence != nil, sitState: furnitureUses[actor]?.sitState ?? .notSitting,
            isDead: presence?.isDead ?? false, isKnockedDown: isKnockedDown,
            usesTree: store.treeFile(of: idle).map { $0 == world?.rootBehavior(of: actor) } ?? false
        )
        if let refusal = ScriptedIdleRules.refusal(facts) {
            return forcingIdleStop(refusal, on: actor)
        }
        if world?.isGraphStarting(actor) == true {
            return .noGraph
        }
        if entryIsPending(of: actor) {
            guard selector(for: actor, target: target).select(roots: [record]).chosen != nil
            else { return forcingIdleStop(.conditions, on: actor) }
            sessions[actor]?.scripted = SavedIdlePlay(idle: idle, target: target)
            return nil
        }
        lastStartRaised = false
        let report = fireIdle(idle, on: actor, target: target, ignoringConditions: false)
        let took = report?.source == Self.pairedSource
            ? (report?.seconds ?? 0) > 0 : lastStartRaised
        return ScriptedIdleRules.result(report, tookEvent: took).map {
            forcingIdleStop($0, on: actor)
        }
    }

    /// The source of an instant furniture entry.
    static let instantSource = "instant"

    /// An instant entry whose event still has to reach the actor's graph.
    func entryIsPending(of actor: ReferenceKey) -> Bool {
        guard let session = sessions[actor] else { return false }
        if let waiting = session.waiting {
            return waiting.source == Self.instantSource
        }
        guard let playing = session.playing, playing.source == Self.instantSource else {
            return false
        }
        return playing.canHandOver && world?.runsOwnGraph(actor) == true
    }

    /// Whether the graph of a seated actor still starts, or has not taken the entry yet.
    func entryWaitsForGraph(of actor: ReferenceKey) -> Bool {
        world?.isGraphStarting(actor) == true || entryIsPending(of: actor)
    }

    /// An entry that ends by itself waits for the graph, because only a held idle is handed
    /// over to a graph that starts later.
    func waitsForGraph(source: String, on actor: ReferenceKey) -> Bool {
        source == Self.instantSource && actor != .player
            && world?.isGraphStarting(actor) == true
    }

    /// Sends the script's idle in the frame after the entry, or at once when the graph
    /// refused the entry. The conditions are not tested again.
    func sendScripted(on actor: IdleActorPresence, entryWaited: Bool) {
        guard let scripted = sessions[actor.key]?.scripted else { return }
        if entryWaited, sessions[actor.key]?.playing?.throughGraph == true {
            return
        }
        sessions[actor.key]?.scripted = nil
        guard !actor.isDead else { return }
        fireIdle(scripted.idle, on: actor.key, target: scripted.target, ignoringConditions: true)
    }

    /// A refused idle stops the current one when the graph's `bForceIdleStop` is true.
    func forcingIdleStop(
        _ refusal: ScriptedIdleRefusal, on actor: ReferenceKey
    ) -> ScriptedIdleRefusal {
        if world?.idleGraphFlag(ScriptedIdleRules.forceIdleStopVariable, on: actor) == true {
            endIdle(of: actor)
            sessions[actor] = nil
        }
        return refusal
    }
}
