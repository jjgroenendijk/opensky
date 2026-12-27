// Resolves `hkbBehaviorReferenceGenerator`: each referenced file (`mt_behavior.hkx`)
// becomes its own instance with the parent's skeleton and clip source. Variables pass
// down by name, and each one the child writes passes back up; events pass both ways
// one pass late. Only the child's `pending`
// queue goes up, so events do not echo forever. A reference reached twice runs once,
// and an ancestor cycle is refused by name. See docs/skyrim/animation/behavior-clips.md.

import Foundation
import OpenSkyFormatsAnimation

nonisolated extension BehaviorGraphInstance {
    /// Where a named behavior file comes from. The engine answers by loading it out
    /// of the install; a test answers from a table it built in code.
    public protocol ReferenceSource {
        /// The graph `name` refers to, built over `skeleton` and `clips`, or nil
        /// when this source cannot supply it.
        func behavior(
            named name: String,
            skeleton: BehaviorSkeleton,
            clips: any BehaviorClipSource
        ) -> BehaviorGraphInstance?
    }
}

nonisolated extension BehaviorGraphInstance.ChildGraphs {
    /// Evaluates one behavior reference, or the reference pose with a tally
    /// entry when the name cannot be resolved.
    func evaluateBehaviorReference(
        _ generator: HKBBehaviorReferenceGenerator,
        deltaTime: Float
    ) -> BehaviorPose {
        guard
            let name = generator.behaviorName,
            let child = referencedGraph(named: name)
        else {
            graph.tally.note(.unresolvedBehaviorReference)
            return graph.skeleton.restPose
        }
        if let memo = graph.referencedResults[name] {
            return memo.pose
        }
        let key = Self.referenceKey(name)
        pushVariables(into: child)
        child.nodeMemory.isSilenced = graph.events.isMuted
        if !child.nodeMemory.isSilenced {
            pushEvents(into: child, key: key)
        }
        child.holdsSynchronizedClips = graph.holdsSynchronizedClips
        child.nodeMemory.isSettling = graph.nodeMemory.isSettling
        let result = child.update(deltaTime: deltaTime)
        if child.isWaitingForClip {
            graph.isWaitingForClip = true
        }
        graph.referencedResults[name] = result
        if child.nodeMemory.isSilenced {
            graph.pulledEventNames[key] = nil
        } else {
            graph.unboundEvents += result.unboundEvents
            graph.unmatchedAnnotations += result.unmatchedAnnotations
            graph.pulledEventNames[key] = pullEvents(from: child)
        }
        pullVariables(from: child)
        graph.activeStatesThisUpdate += child.activeStates
        graph.playedSequencesThisUpdate += child.playedSequences
        if let tag = child.stateTag {
            graph.noteStateTag(tag)
        }
        graph.synchronizedMarkThisUpdate = graph.synchronizedMarkThisUpdate ?? child
            .synchronizedMark
        return result.pose
    }

    /// Deactivates the child when its reference stops being reached, so the next
    /// activation enters every machine at its start state again. Skipped while
    /// another reference to the same file ran this update.
    func noteReferenceDeactivation(_ generator: HKBBehaviorReferenceGenerator) {
        guard
            let name = generator.behaviorName,
            graph.referencedResults[name] == nil else { return }
        let key = Self.referenceKey(name)
        graph.pulledEventNames[key] = nil
        guard let found = graph.referencedGraphs[key], let child = found, child.isActive else {
            return
        }
        // The child is between updates, so its last update's writes must not count as fresh.
        child.variablesWrittenThisUpdate = []
        child.nodeMemory.isSilenced = graph.events.isMuted
        child.events.discardAll()
        child.deactivate()
        _ = pullEvents(from: child)
        child.events.discardAll()
        child.nodeMemory.isSilenced = false
        pullVariables(from: child)
    }

    /// The child instance for `name`, loaded once. A miss is remembered as a
    /// miss so a graph naming an absent file does not retry the load every
    /// frame. A name lookup passes `talliesMiss` false: it reached no reference.
    func referencedGraph(named name: String, talliesMiss: Bool = true) -> BehaviorGraphInstance? {
        let key = Self.referenceKey(name)
        if let cached = graph.referencedGraphs[key] {
            return cached
        }
        guard let references = graph.references, !graph.referenceAncestry.contains(key) else {
            graph.referencedGraphs[key] = BehaviorGraphInstance?.none
            return nil
        }
        let child = references.behavior(
            named: name,
            skeleton: graph.skeleton,
            clips: graph.clipSource
        )
        child?.references = references
        child?.characterProperties = graph.characterProperties
        child?.speedSamples = graph.speedSamples
        child?.nodeMemory.stateTags.clock = graph.nodeMemory.stateTags.clock
        child?.referenceAncestry = graph.referenceAncestry.union([key])
        graph.referencedGraphs[key] = child
        if child == nil, talliesMiss {
            graph.tally.note(.unresolvedBehaviorReference)
        }
        return child
    }

    /// Hands the running referenced graphs the current variables, so a condition there can be
    /// tested before their own update.
    func refreshVariables() {
        for case let child? in graph.referencedGraphs.values where child.isActive {
            pushVariables(into: child)
            child.childGraphs.refreshVariables()
        }
    }

    /// Copies every variable the child declares and the parent also declares.
    /// Names the child alone declares keep whatever its own file initialized
    /// them to, which is what a sub-behavior's private state is.
    func pushVariables(into child: BehaviorGraphInstance) {
        for name in child.variables.names {
            guard let name, let value = graph.variables.value(of: name) else { continue }
            child.setVariable(value, named: name)
        }
    }

    /// Copies up each variable the child wrote that the parent also declares. Havok keeps
    /// one variable set per character, so `IsEquipping`, which `weapequip.hkx` writes while
    /// its equip machine runs, reaches the parent and the engine.
    private func pullVariables(from child: BehaviorGraphInstance) {
        for index in child.variablesWrittenThisUpdate.sorted() {
            guard
                child.variables.names.indices.contains(index),
                let name = child.variables.names[index],
                let value = child.variables.value(at: index),
                let target = graph.variables.index(of: name)
            else { continue }
            graph.writeVariable(value, at: target)
        }
    }

    /// Raises the parent's currently active events on the child, minus the ones
    /// this same child raised on the update the parent pulled from. Those are
    /// already queued on the child by its own raise, so pushing them back would
    /// deliver one event to the child twice.
    private func pushEvents(into child: BehaviorGraphInstance, key: String) {
        let echoed = graph.pulledEventNames[key] ?? []
        for event in graph.events.active {
            guard let name = event.name, !echoed.contains(name) else { continue }
            child.raiseEvent(named: name, payload: event.payload)
        }
    }

    /// Raises what the child's own nodes raised during its update back on the
    /// parent, visible to the parent's next pass.
    ///
    /// The child's `pending` queue, not the `firedEvents` its update returned:
    /// see the echo note in this file's header comment.
    private func pullEvents(from child: BehaviorGraphInstance) -> Set<String> {
        var raised: Set<String> = []
        for event in child.events.pending {
            guard let name = event.name else { continue }
            if graph.events.raise(named: name, payload: event.payload) {
                raised.insert(name)
            } else {
                graph.unboundEvents.append(name)
            }
        }
        return raised
    }

    /// Behavior names are compared case-insensitively on the file name alone,
    /// because a reference spells the name the project's `m_behaviorFilenames`
    /// spells it and those carry mixed case and mixed separators.
    public static func referenceKey(_ name: String) -> String {
        let file = name.replacingOccurrences(of: "/", with: "\\")
            .split(separator: "\\").last.map(String.init) ?? name
        return file.lowercased()
    }
}
