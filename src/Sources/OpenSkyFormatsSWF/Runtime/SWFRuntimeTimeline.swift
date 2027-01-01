// Timeline execution: entering a frame, its control tags, its DoAction blocks,
// and the four goto forms. One step forward applies one frame's tags; any other
// jump replays from frame 1 and reconciles (`SWFRuntimeGoto.swift`). Only the
// destination frame's DoAction blocks run.

import Foundation

nonisolated extension SWFMovieRuntime {
    /// The frames a node actually decoded. A sprite's declared `FrameCount` can
    /// exceed them, so indexing uses this and `_totalframes` uses the
    /// declaration.
    public func frames(of node: SWFDisplayObject) -> [SWFTimelineFrame] {
        node.timeline?.frames ?? []
    }

    /// The last label at or before the playhead, as Flash 9's `_currentlabel` reads.
    /// A CLIK button's label names its state, such as `over` when focused.
    public func currentFrameLabel(of node: SWFDisplayObject) -> String? {
        let frames = frames(of: node)
        guard !frames.isEmpty else { return nil }
        let last = min(max(0, node.currentFrame), frames.count - 1)
        return frames[...last].last { $0.label != nil }?.label
    }

    /// Moves `node`'s playhead to `index` and executes that frame.
    public func enterFrame(_ index: Int, of node: SWFDisplayObject) {
        let frames = frames(of: node)
        guard node.isClip, !frames.isEmpty else {
            return
        }
        let target = min(max(0, index), frames.count - 1)
        inPlacementBatch {
            if target == node.currentFrame + 1 {
                apply(frame: frames[target], to: node)
            } else if target != node.currentFrame {
                reconcile(to: target, of: node, frames: frames)
            }
        }
        node.currentFrame = target
        markDirty()
        runActions(of: frames[target], on: node)
    }

    /// `gotoAndStop` / `gotoAndPlay` by zero-based frame index.
    public func gotoFrame(_ index: Int, of node: SWFDisplayObject, play: Bool) {
        node.isPlaying = play
        enterFrame(index, of: node)
    }

    /// `gotoAndStop("label")` / `ActionGoToLabel`. An unknown label leaves the
    /// playhead alone, as in Flash, and lands in the tally's unset names.
    public func gotoLabel(_ label: String, of node: SWFDisplayObject, play: Bool) {
        guard let index = node.timeline?.frameIndex(forLabel: label) else {
            runtime.noteUnset("gotoAndStop(\(label))")
            node.isPlaying = play
            return
        }
        gotoFrame(index, of: node, play: play)
    }

    /// The AS2 timeline opcodes, once the host resolved their target.
    public func perform(_ command: AS2TimelineCommand, on node: SWFDisplayObject) {
        switch command {
        case .stop:
            node.isPlaying = false
            markDirty()
        case .play:
            node.isPlaying = true
            markDirty()
        case let .gotoFrame(number):
            gotoFrame(number, of: node, play: node.isPlaying)
        case let .gotoLabel(label):
            gotoLabel(label, of: node, play: node.isPlaying)
        }
    }

    // MARK: - Frame execution

    private func apply(frame: SWFTimelineFrame, to node: SWFDisplayObject) {
        frame.forEachStep { placement in
            place(placement, into: node)
        } remove: { depth in
            // Unload is dispatched while the child is still attached, so
            // `_root` and `_parent` still resolve inside the handler.
            if let removed = node.child(atDepth: depth) {
                dispatchPlacementLifecycle(removed, phase: .unloaded)
            }
            node.removeChild(atDepth: depth)
        }
    }

    private func runActions(of frame: SWFTimelineFrame, on node: SWFDisplayObject) {
        FrameActions(owner: self).runActions(of: frame, on: node)
    }

    // MARK: - Placement

    /// PlaceObject semantics against a live tree: no character id plus
    /// `PlaceFlagMove` modifies the occupant, both replaces the character while
    /// keeping the occupant's state, and neither places a fresh instance.
    private func place(_ placement: SWFPlacement, into parent: SWFDisplayObject) {
        let existing = parent.child(atDepth: placement.depth)
        guard let characterId = placement.characterId else {
            guard placement.isMove, let existing else {
                return
            }
            apply(placement, to: existing)
            return
        }
        if placement.isMove, let existing, existing.characterId == characterId {
            apply(placement, to: existing)
            return
        }
        guard let node = makeDisplayObject(characterId: characterId) else {
            return
        }
        if placement.isMove, let existing {
            node.matrix = existing.matrix
            node.colorTransform = existing.colorTransform
            node.name = existing.name
            node.clipDepth = existing.clipDepth
            node.effects = existing.effects
        }
        apply(placement, to: node)
        if let replaced = parent.child(atDepth: placement.depth) {
            dispatchPlacementLifecycle(replaced, phase: .unloaded)
        }
        parent.addChild(node, atDepth: placement.depth)
        placeSubtree(node)
    }

    func apply(_ placement: SWFPlacement, to node: SWFDisplayObject) {
        PlacementApply(owner: self).apply(placement, to: node)
    }

    /// A script-made instance, such as `attachMovie`: placed and constructed before
    /// the call returns, because the script uses it next.
    public func bringUp(_ node: SWFDisplayObject) {
        inPlacementBatch {
            placeSubtree(node)
        }
    }

    /// Builds a placed instance's own frame 1 and queues its constructor. A frame's
    /// constructors run after all its placements, so a constructor that reads a
    /// sibling placed later, as the race menu's panels do, finds it.
    func placeSubtree(_ node: SWFDisplayObject) {
        let frames = frames(of: node)
        if node.isClip, !frames.isEmpty {
            apply(frame: frames[0], to: node)
            node.currentFrame = 0
        }
        pendingConstructions.append(node)
    }

    /// Runs `body`, then constructs what it placed, children before parents. Every
    /// constructor runs before any `onLoad`: the race menu's panels add listeners
    /// in `onLoad` to a bottom-bar button that a later constructor sets up.
    func inPlacementBatch(_ body: () -> Void) {
        let outer = pendingConstructions
        pendingConstructions = []
        body()
        let placed = pendingConstructions
        pendingConstructions = outer
        for node in placed {
            constructRegisteredClass(for: node)
        }
        for node in placed {
            dispatchPlacementLifecycle(node, phase: .constructed)
            if let first = frames(of: node).first {
                runActions(of: first, on: node)
            }
        }
    }
}

extension SWFMovieRuntime {
    /// Applies a timeline placement to a clip.
    nonisolated struct PlacementApply {
        let owner: SWFMovieRuntime

        func apply(_ placement: SWFPlacement, to node: SWFDisplayObject) {
            let globalMouseHandlers = owner.globalMouseHandlers
            if let matrix = placement.matrix, !node.scriptOwnsDisplay {
                node.matrix = matrix
            }
            if let colorTransform = placement.colorTransform, !node.scriptOwnsDisplay {
                node.colorTransform = colorTransform
            }
            if let name = placement.name {
                node.name = name
                node.parent?.bindName(of: node)
            }
            if let clipDepth = placement.clipDepth {
                node.clipDepth = clipDepth
            }
            node.effects.update(from: placement)
            if let clipActions = placement.clipActions {
                node.clipActions = clipActions
                globalMouseHandlers.refresh(node)
                if !clipActions.allEvents.isDisjoint(with: [.keyDown, .keyUp, .keyPress]) {
                    owner.noteKeyClipHandler()
                }
            }
        }
    }
}

extension SWFMovieRuntime {
    /// Runs the actions of a timeline frame.
    nonisolated struct FrameActions {
        let owner: SWFMovieRuntime

        func runActions(of frame: SWFTimelineFrame, on node: SWFDisplayObject) {
            let runtime = owner.runtime
            guard !frame.actions.isEmpty else {
                return
            }
            guard owner.gotoDepth < SWFMovieRuntime.maximumGotoDepth else {
                // A frame action that jumps its own clip re-enters this path; the
                // dropped blocks are counted rather than silently skipped.
                owner.noteDroppedFrameActions(frame.actions.count)
                return
            }
            owner.gotoDepth += 1
            defer { owner.gotoDepth -= 1 }
            for block in frame.actions {
                AS2Interpreter.execute(in: runtime, block, target: node.object)
            }
        }
    }
}
