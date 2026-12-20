// Event dispatch: handler members (`clip.onPress`, used by CLIK), CLIPACTIONS
// handlers, and broadcaster listeners (`Key`, `Mouse`, `Stage`, `Selection`).
// Vanilla movies use CLIPACTIONS almost only for `construct`.
// Spec: SWF v19 chapter 3, PlaceObject2. See docs/skyrim/formats/swf-actions.md.

import Foundation

nonisolated extension SWFMovieRuntime {
    /// Calls a handler member on a node — the `clip.onPress` convention. Looks
    /// the name up through the ordinary prototype chain, so a handler inherited
    /// from a registered class works exactly like one assigned on the instance.
    /// Returns false when the node has no such handler, which is the normal
    /// case and never a fault.
    @discardableResult
    public func dispatch(
        _ handler: String,
        to node: SWFDisplayObject,
        arguments: [AS2Value] = []
    ) -> Bool {
        guard let function = node.object.lookup(handler)?.property.value.functionValue else {
            return false
        }
        AS2Interpreter.invoke(
            in: runtime,
            .object(function),
            thisValue: .object(node.object),
            arguments: arguments
        )
        markDirty()
        return true
    }

    /// Dispatches one clip event to a node: its CLIPACTIONS handlers for that
    /// event first, then the matching handler member. Flash runs both, and a
    /// movie may define either.
    @discardableResult
    public func dispatchClipEvent(
        _ event: SWFClipEventFlags,
        to node: SWFDisplayObject,
        keyCode: UInt8? = nil
    ) -> Bool {
        if node.isButton {
            showButtonState(for: event, on: node)
        }
        var handled = runClipActions(event, on: node, keyCode: keyCode)
        if let name = SWFClipEventFlags.handlerName(for: event) {
            handled = dispatch(name, to: node) || handled
        }
        return handled
    }

    /// Runs every CLIPACTIONS record whose flags include `event`, with the node
    /// as the execution target so `this` and the timeline both point at it.
    /// A `keyPress` record additionally matches on its trapped key code.
    private func runClipActions(
        _ event: SWFClipEventFlags,
        on node: SWFDisplayObject,
        keyCode: UInt8?
    ) -> Bool {
        ClipActionRuns(owner: self).runClipActions(event, on: node, keyCode: keyCode)
    }

    /// A button shows the state the pointer left it in: over after a rollover
    /// or a release, down while pressed, up otherwise.
    private func showButtonState(for event: SWFClipEventFlags, on node: SWFDisplayObject) {
        let label: String
        switch event {
        case .rollOver, .release: label = "_over"
        case .press, .dragOver: label = "_down"
        case .rollOut, .releaseOutside, .dragOut: label = "_up"
        default: return
        }
        gotoLabel(label, of: node, play: false)
        markDirty()
    }

    /// The lifecycle a newly placed instance runs through: `initialize` and
    /// `construct` before the registered class's constructor, then `load`. Flash
    /// writes a component's parameters into its `construct` handler, and the
    /// constructor reads them.
    func dispatchPlacementLifecycle(_ node: SWFDisplayObject, phase: SWFClipLifecycle) {
        switch phase {
        case .initialize:
            dispatchClipEvent(.initialize, to: node)
            dispatchClipEvent(.construct, to: node)
        case .constructed:
            dispatchClipEvent(.load, to: node)
        case .unloaded:
            dispatchClipEvent(.unload, to: node)
        }
    }

    /// `enterFrame` for one tick: the CLIPACTIONS handler plus the
    /// `onEnterFrame` member. Vanilla menus set `onEnterFrame` on the instance —
    /// `startmenu.swf` does it on both `Menu_mc` and `BottomButtons_mc` — so the
    /// member path is the one that matters.
    public func dispatchEnterFrame(of node: SWFDisplayObject, remainingDepth: Int) {
        guard remainingDepth > 0 else {
            return
        }
        if node !== root {
            dispatchClipEvent(.enterFrame, to: node)
        }
        for child in node.children where child.isClip {
            dispatchEnterFrame(of: child, remainingDepth: remainingDepth - 1)
        }
    }

    // MARK: - Broadcasters

    /// Sends a message to every listener a broadcaster object recorded, and
    /// answers how many listeners actually had a handler for it. This is the
    /// `addListener`/`removeListener` convention `Key`, `Mouse`, `Stage`, and
    /// `Selection` share; CLIK's `gfx.managers.InputDelegate` registers itself
    /// on `Key` this way, which is how a vanilla menu sees a keystroke at all.
    @discardableResult
    public func broadcast(
        _ message: String,
        from broadcaster: AS2Object,
        arguments: [AS2Value] = []
    ) -> Int {
        guard let listeners = broadcaster.lookup("_listeners")?.property.value.objectValue else {
            return 0
        }
        var delivered = 0
        for element in listeners.elements {
            guard
                let listener = element.objectValue,
                let function = listener.lookup(message)?.property.value.functionValue
            else {
                continue
            }
            AS2Interpreter.invoke(
                in: runtime,
                .object(function),
                thisValue: .object(listener),
                arguments: arguments
            )
            delivered += 1
        }
        if delivered > 0 {
            markDirty()
        }
        return delivered
    }

    /// A `_global` broadcaster by name (`Key`, `Mouse`, `Stage`, `Selection`).
    func globalBroadcaster(_ name: String) -> AS2Object? {
        runtime.globalObject.lookup(name)?.property.value.objectValue
    }
}

/// Where a placed instance is in its bring-up, for `dispatchPlacementLifecycle`.
nonisolated enum SWFClipLifecycle: Equatable, Sendable {
    /// The instance exists and its own frame 1 is built; the registered class
    /// constructor has not run yet.
    case initialize
    /// The constructor has run.
    case constructed
    /// The instance left the display list.
    case unloaded
}

nonisolated extension SWFClipEventFlags {
    /// The handler-member name Flash gives each clip event. `initialize`,
    /// `construct`, and `keyPress` are absent because they have no member form:
    /// the first two are CLIPACTIONS-only and the third traps a specific key.
    private static let handlerNames: [UInt32: String] = [
        load.rawValue: "onLoad", enterFrame.rawValue: "onEnterFrame",
        unload.rawValue: "onUnload", mouseMove.rawValue: "onMouseMove",
        mouseDown.rawValue: "onMouseDown", mouseUp.rawValue: "onMouseUp",
        keyDown.rawValue: "onKeyDown", keyUp.rawValue: "onKeyUp",
        data.rawValue: "onData", press.rawValue: "onPress",
        release.rawValue: "onRelease", releaseOutside.rawValue: "onReleaseOutside",
        rollOver.rawValue: "onRollOver", rollOut.rawValue: "onRollOut",
        dragOver.rawValue: "onDragOver", dragOut.rawValue: "onDragOut"
    ]

    public static func handlerName(for event: SWFClipEventFlags) -> String? {
        handlerNames[event.rawValue]
    }
}

nonisolated extension SWFClipActions {
    /// The action blocks `event` runs, in order. A key press runs only the blocks
    /// that trap no key or trap `keyCode`. Nil when the clip has no records.
    func actions(for event: SWFClipEventFlags, keyCode: UInt8?) -> [SWFActionBlock]? {
        guard !records.isEmpty else { return nil }
        return records.filter { record in
            guard record.events.contains(event) else { return false }
            guard event == .keyPress, let trapped = record.keyCode else { return true }
            return trapped == keyCode
        }.map(\.actions)
    }
}

extension SWFMovieRuntime {
    /// Runs the clip actions of one event.
    nonisolated struct ClipActionRuns {
        let owner: SWFMovieRuntime

        func runClipActions(
            _ event: SWFClipEventFlags,
            on node: SWFDisplayObject,
            keyCode: UInt8?
        ) -> Bool {
            let runtime = owner.runtime
            guard let actions = node.clipActions?.actions(for: event, keyCode: keyCode) else {
                return false
            }
            var ran = false
            for block in actions {
                let target = node.isButton ? (node.parent ?? node) : node
                AS2Interpreter.execute(in: runtime, block, target: target.object)
                ran = true
            }
            if ran {
                owner.markDirty()
            }
            return ran
        }
    }
}
