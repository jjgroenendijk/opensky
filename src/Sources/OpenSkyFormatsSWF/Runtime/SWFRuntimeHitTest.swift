// Pointer hit testing: walks paint order in reverse, respecting `_visible`,
// the matrix chain, and clip layers. A shape is hit on its triangles, a clip through
// what it holds, a button on its HitTest area, and text on its box.

import Foundation
import simd

/// What a hit test found: the topmost mouse-enabled node under the pointer, and
/// the topmost node of any kind, which is what a diagnostic readout wants.
nonisolated struct SWFHitResult {
    /// The node that should receive `onPress`, or nil when the pointer is over
    /// nothing interactive.
    let target: SWFDisplayObject?
    /// The topmost drawable node or alpha-0 hit area under the pointer, interactive
    /// or not.
    let topmost: SWFDisplayObject?
}

nonisolated extension SWFMovieRuntime {
    /// The handler members that make a clip mouse-enabled. Flash routes a mouse
    /// event to a clip only when the clip can handle one; CLIK's `Button`
    /// assigns `onPress`, `onRelease`, `onRollOver`, and `onRollOut` in
    /// `configUI`, so the presence of any of them is the test.
    static let mouseHandlerNames = [
        "onPress", "onRelease", "onReleaseOutside", "onRollOver", "onRollOut",
        "onDragOver", "onDragOut", "onMouseDown", "onMouseUp"
    ]

    /// Hit tests the whole tree at a point in stage twips.
    func hitTest(stageTwips point: SIMD2<Float>) -> SWFHitResult {
        var search = HitSearch(runtime: self, point: point)
        search.walk(node: root, transform: .identity, depth: 0)
        return SWFHitResult(target: search.target, topmost: search.topmost)
    }

    /// True when the node itself can consume a mouse event, either through a
    /// handler member or a CLIPACTIONS mouse handler.
    func isMouseEnabled(_ node: SWFDisplayObject) -> Bool {
        MouseEnabling().isMouseEnabled(node)
    }

    /// True when the point falls inside the node's own character bounds,
    /// expressed in the node's local space.
    func containsLocally(_ node: SWFDisplayObject, localPoint: SIMD2<Float>) -> Bool {
        localBounds(of: node).contains(localPoint)
    }
}

nonisolated extension SWFDisplayObject {
    /// A node drawn at alpha 0 catches the pointer only as a hit area; nothing inside it does.
    var isTransparent: Bool {
        colorTransform.multiply.w <= 0 && colorTransform.add.w <= 0
    }
}

nonisolated extension SWFClipEventFlags {
    /// Every mouse-driven clip event, for deciding whether a node is a mouse
    /// target without naming each flag at the call site.
    static let mouseEvents: SWFClipEventFlags = [
        .mouseMove, .mouseDown, .mouseUp, .press, .release, .releaseOutside,
        .rollOver, .rollOut, .dragOver, .dragOut
    ]
}

/// Depth-first walk carrying the point down into each node's local space.
/// Children are visited in reverse paint order so the first mouse-enabled hit
/// is the topmost one.
nonisolated extension SWFMovieRuntime {
    private struct HitSearch {
        let runtime: SWFMovieRuntime
        /// The probe point, in stage twips.
        let point: SIMD2<Float>
        var target: SWFDisplayObject?
        var topmost: SWFDisplayObject?

        /// True once both answers are settled and the walk can stop early.
        private var isSettled: Bool {
            target != nil && topmost != nil
        }

        /// True when something under the node draws at the point.
        @discardableResult
        mutating func walk(node: SWFDisplayObject, transform: SWFTransform, depth: Int) -> Bool {
            guard depth < SWFDisplayObject.maximumTreeDepth, !isSettled else {
                return false
            }
            var hit = false
            let masks = maskRanges(of: node, transform: transform)
            for child in node.children.reversed() where child.isVisible && child.clipDepth == nil {
                guard !isMasked(child, by: masks) else {
                    continue
                }
                let childTransform = transform
                    .concatenating(SWFTransform(matrix: child.matrix))
                let childHit = child.isTransparent
                    ? visitHitArea(child, transform: childTransform)
                    : visit(child, transform: childTransform, depth: depth)
                hit = hit || childHit
                if isSettled {
                    return true
                }
            }
            return hit
        }

        /// An alpha-0 clip with its own mouse handler is a hit area, as in Flash: it
        /// catches the pointer where its shapes lie. Nothing inside it is a target, so a
        /// page faded to alpha 0 does not take its rows' clicks.
        private mutating func visitHitArea(
            _ child: SWFDisplayObject,
            transform: SWFTransform
        ) -> Bool {
            guard
                runtime.isMouseEnabled(child),
                let inverse = transform.inverted,
                runtime.draws(child, at: inverse.apply(point))
            else {
                return false
            }
            if topmost == nil {
                topmost = child
            }
            if target == nil {
                target = child
            }
            return true
        }

        private mutating func visit(
            _ child: SWFDisplayObject,
            transform: SWFTransform,
            depth: Int
        ) -> Bool {
            var hit = false
            if child.isClip {
                hit = walk(node: child, transform: transform, depth: depth + 1)
                if isSettled {
                    return true
                }
            }
            if !child.isClip || child.isButton, let inverse = transform.inverted {
                hit = runtime.draws(child, at: inverse.apply(point))
            }
            guard hit else {
                return false
            }
            // A clip draws nothing itself; what it holds was tested above. A button's area
            // need not be drawn, so the button then stands for it.
            if topmost == nil, !child.isClip || child.isButton {
                topmost = child
            }
            if target == nil, runtime.isMouseEnabled(child) {
                target = child
            }
            return true
        }

        /// The clip layers active in a node's child list, each as the depth range it
        /// masks plus the stage-space box the mask covers. A `ClipDepth` layer masks
        /// depths `(depth, clipDepth]`, which is the same rule the scene generator
        /// uses to emit `beginClip` / `endClip`.
        private func maskRanges(
            of node: SWFDisplayObject,
            transform: SWFTransform
        ) -> [(range: ClosedRange<UInt16>, box: SWFBoundsBox)] {
            node.children.compactMap { child in
                guard let clipDepth = child.clipDepth, clipDepth >= child.depth else {
                    return nil
                }
                let box = runtime.localBounds(of: child).transformed(
                    by: transform.concatenating(SWFTransform(matrix: child.matrix))
                )
                return (child.depth ... clipDepth, box)
            }
        }

        private func isMasked(
            _ child: SWFDisplayObject,
            by masks: [(range: ClosedRange<UInt16>, box: SWFBoundsBox)]
        ) -> Bool {
            masks.contains { mask in
                mask.range.contains(child.depth) && !mask.box.contains(point)
            }
        }
    }
}

extension SWFMovieRuntime {
    /// Says whether a clip takes mouse input.
    nonisolated struct MouseEnabling {
        func isMouseEnabled(_ node: SWFDisplayObject) -> Bool {
            guard node.isClip else {
                return false
            }
            if node.isButton {
                return true
            }
            if let events = node.clipActions?.allEvents, !events.isDisjoint(with: .mouseEvents) {
                return true
            }
            return SWFMovieRuntime.mouseHandlerNames.contains { node.object.lookup($0) != nil }
        }
    }
}
