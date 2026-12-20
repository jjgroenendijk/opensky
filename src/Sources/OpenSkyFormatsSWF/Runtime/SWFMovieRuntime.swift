// One running movie: the decoded movie, one `AS2Runtime` and so one `_global`,
// the mutable display tree, and an explicit tick. Bring-up runs every
// DoInitAction, then the root's frame-1 control tags, then its frame-1 DoAction
// blocks. Nothing reads a clock (docs/opensky/ui/swf-layer.md).

import Foundation

nonisolated public final class SWFMovieRuntime {
    /// The decoded movie plus its resolved external fonts.
    public let movieScene: SWFMovieScene
    public let runtime: AS2Runtime

    /// `_root` / `_level0`.
    public let root: SWFDisplayObject
    /// `MovieClip.prototype` — where the clip methods live, and what a class
    /// registered against a sprite ultimately inherits from.
    public let movieClipPrototype: AS2Object
    /// `TextField.prototype`.
    public let textFieldPrototype: AS2Object

    /// Ticks applied since bring-up. Reported, never used as a time source.
    public private(set) var tickCount = 0
    /// True when the display tree changed since the last `makeScene()`.
    public private(set) var isDirty = true
    /// Instantiations refused because the tree hit `maximumNodes`.
    public private(set) var droppedInstantiations = 0
    /// Frame DoAction blocks skipped because a frame action re-entered its own
    /// clip past `maximumGotoDepth`.
    private(set) var droppedFrameActions = 0
    /// True once `start()` has run.
    public private(set) var isStarted = false
    /// What `Selection.setFocus` last pointed at. An unconsumed key falls back
    /// to this node's own handler; the CLIK framework does its own focus
    /// bookkeeping on top.
    public weak var focusTarget: SWFDisplayObject?
    /// Accepted `Selection.setFocus` calls, so a test can assert focus moved
    /// without depending on which node it moved to.
    public var focusChanges = 0
    /// Connected gamepads. Each adds a GFx controller beside keyboard and mouse.
    public internal(set) var gamepadCount = 0
    /// The last `SetPlatform` call, replayed when a gamepad connects or leaves.
    var platformCall: SWFPlatformCall?
    /// Text fields `createTextField` made, by their runtime character id.
    var scriptEditTexts: [UInt16: SWFEditText] = [:]
    /// Loaded movies whose DoInitAction blocks already ran, by sprite id.
    var startedLoadables: Set<UInt16> = []
    /// Nesting guard for a frame action that jumps the same clip again.
    var gotoDepth = 0
    /// Instances placed in the current batch, waiting for their constructors.
    var pendingConstructions: [SWFDisplayObject] = []
    /// Live pointer and key state.
    public let input = SWFRuntimeInputState()
    /// `setInterval` / `setTimeout` callbacks, fired from `advance()`.
    public let timers = SWFRuntimeTimers()
    let hitMeshes = HitMeshes()
    /// Both directions of the `GameDelegate` bridge, bounded.
    public internal(set) var invokeLog = SWFInvokeLog()
    /// Resolves a `$TOKEN` text when a field is read, as Scaleform's translator does.
    /// Nil shows every text as written.
    public var textTranslator: ((String) -> String)?
    /// Engine-side handlers a movie may call by name.
    public var hostFunctions: [String: SWFHostFunction] = [:]
    /// The last arguments of each handled call. A main-actor answer reads a list the
    /// movie passed from here, because the values cannot cross actors.
    public var lastHostArguments: [String: [AS2Value]] = [:]
    /// Placements that attached a key CLIPACTIONS handler. Zero across the whole
    /// vanilla install, which is what lets key dispatch skip the tree walk.
    private(set) var keyClipHandlers = 0
    /// Clips that currently expose one of Flash's three global mouse handlers.
    public let globalMouseHandlers = SWFGlobalMouseHandlerRegistry()

    /// Display nodes one movie may hold. Vanilla menus build a few hundred; a
    /// runaway `attachMovie` loop is what this stops.
    public static let maximumNodes = 4096
    /// How deep a `gotoAndStop` inside a frame action may re-enter.
    static let maximumGotoDepth = 8
    /// How far below the root the engine looks for a menu's `handleInput`.
    static let maximumHandlerDepth = 3
    /// Longest interval a movie may schedule, in ticks. A minute at 60 frames
    /// per second, which is far past anything a menu waits for.
    static let maximumTimerTicks = 3600

    /// Every class preamble runs `if (!_global.gfx) _global.gfx = new Object()` for its
    /// package roots, and CLIK `UIComponent.onLoad` tests `_global.CLIK_loadCallback`.
    public static let unsetGlobals: Set = ["gfx", "Shared", "Components", "CLIK_loadCallback"]

    public var movie: SWFMovie {
        movieScene.movie
    }

    public var tally: AS2Tally {
        runtime.tally
    }

    /// Live node count, walked on demand (the tree is small).
    public var nodeCount: Int {
        root.nodeCount()
    }

    var globalMouseHandlerClips: Int {
        globalMouseHandlers.count
    }

    public init(movieScene: SWFMovieScene, limits: AS2Limits = .standard) {
        self.movieScene = movieScene
        let host = SWFMovieRuntime.Host()
        runtime = AS2Runtime(
            swfVersion: movieScene.movie.version, host: host, limits: limits
        )
        root = SWFDisplayObject(
            content: .clip(nil),
            timeline: movieScene.movie.timeline,
            frameCount: max(1, movieScene.movie.timeline.frames.count)
        )
        let natives = SWFMovieRuntime.install(into: runtime, movie: movieScene.movie)
        movieClipPrototype = natives.movieClipPrototype
        textFieldPrototype = natives.textFieldPrototype
        root.object.prototype = movieClipPrototype
        runtime.unsetGlobals = Self.unsetGlobals
        host.owner = self
    }

    /// Runs the bring-up sequence. Safe to call once; later calls are ignored.
    public func start() {
        guard !isStarted else {
            return
        }
        isStarted = true
        for initAction in movie.initActions {
            AS2Interpreter.execute(in: runtime, initAction, target: root.object)
        }
        enterFrame(0, of: root)
        markDirty()
    }

    /// One explicit tick: every playing clip advances one frame. Call it from
    /// the engine's frame loop, never from a timer inside the layer.
    public func advance() {
        guard isStarted else {
            start()
            return
        }
        tickCount += 1
        advancePlayhead(of: root)
        dispatchEnterFrame(of: root, remainingDepth: SWFDisplayObject.maximumTreeDepth)
        fireDueTimers()
    }

    /// Advances a clip and then its children, so a parent that replaced its
    /// children this tick does not also step the replacements.
    private func advancePlayhead(of node: SWFDisplayObject) {
        let children = node.children
        if node.isClip, node.isPlaying, node.frameCount > 1 {
            let next = (node.currentFrame + 1) % node.frameCount
            enterFrame(next, of: node)
        }
        for child in children where child.isClip {
            advancePlayhead(of: child)
        }
    }

    /// Calls an ActionScript function the movie defined, with the root clip as
    /// the default receiver — the engine-to-movie direction of the bridge.
    @discardableResult
    public func invoke(
        _ name: String,
        on target: SWFDisplayObject? = nil,
        arguments: [AS2Value] = []
    ) -> AS2ExecutionResult {
        let receiver = target ?? root
        guard let function = receiver.object.lookup(name)?.property.value.functionValue else {
            runtime.noteMissing(name)
            return .empty
        }
        markDirty()
        return AS2Interpreter.invoke(
            in: runtime,
            .object(function),
            thisValue: .object(receiver.object),
            arguments: arguments
        )
    }

    public func markDirty() {
        isDirty = true
    }

    func noteDroppedFrameActions(_ count: Int) {
        droppedFrameActions += count
    }

    public func clearInvokeLog() {
        invokeLog.clear()
    }

    func noteKeyClipHandler() {
        keyClipHandlers += 1
    }

    /// Clears the dirty flag; the scene generator calls it after it reads the
    /// tree.
    public func clearDirty() {
        isDirty = false
    }

    // MARK: - Instantiation

    /// Builds the display object for a character id, wiring its ActionScript
    /// face. Returns nil for a character that cannot be placed (a font, a
    /// bitmap, or an id the dictionary does not hold).
    public func makeDisplayObject(characterId: UInt16) -> SWFDisplayObject? {
        guard nodeCount < SWFMovieRuntime.maximumNodes else {
            droppedInstantiations += 1
            return nil
        }
        let node = movie.displayObject(
            characterId: characterId,
            prototypes: (clip: movieClipPrototype, textField: textFieldPrototype)
        )
        if let node, case .clip = node.content, !node.isButton {
            globalMouseHandlers.observe(node)
        }
        return node
    }

    /// Runs the class registered against a placed character's linkage name,
    /// with the display object as `this`. This plus running DoInitAction first
    /// is the whole reason a vanilla menu comes alive. The instance takes the class
    /// prototype before its `initialize` and `construct` handlers, so a component
    /// parameter they set reaches the class's setter before the constructor reads it.
    func constructRegisteredClass(for node: SWFDisplayObject) {
        let constructor = node.characterId
            .flatMap { movie.exportedIds[$0] }
            .flatMap { runtime.registeredClass(named: $0) }
        if let constructor {
            if let prototype = constructor.lookup("prototype")?.property.value.objectValue {
                node.object.prototype = prototype
            }
            node.object.define(
                .object(constructor), for: "__constructor__", flags: [.dontEnumerate, .dontDelete]
            )
        }
        dispatchPlacementLifecycle(node, phase: .initialize)
        if let constructor {
            AS2Interpreter.invoke(
                in: runtime,
                .object(constructor),
                thisValue: .object(node.object)
            )
        }
    }

    /// `attachMovie(linkageName, instanceName, depth)`: instantiates an exported
    /// character into a parent clip. Returns the new node, or nil when the
    /// linkage name names nothing placeable.
    public func attach(
        linkage: String,
        into parent: SWFDisplayObject,
        depth: UInt16,
        name: String?
    ) -> SWFDisplayObject? {
        guard
            let characterId = movie.exportedNames[linkage],
            let node = makeDisplayObject(characterId: characterId)
        else {
            runtime.noteUnset("attachMovie(\(linkage))")
            return nil
        }
        node.name = name
        parent.addChild(node, atDepth: depth)
        bringUp(node)
        markDirty()
        return node
    }
}

nonisolated extension SWFMovie {
    /// A fresh display node for the character `characterId` places, or nil for a
    /// character with no node. The runtime counts and tracks it.
    func displayObject(
        characterId: UInt16, prototypes: (clip: AS2Object, textField: AS2Object)
    ) -> SWFDisplayObject? {
        switch characters[characterId] {
        case let .sprite(sprite):
            let node = SWFDisplayObject(
                content: .clip(characterId),
                timeline: sprite.timeline,
                frameCount: max(1, Int(sprite.frameCount))
            )
            node.object.prototype = prototypes.clip
            return node
        case let .button(button):
            let node = SWFDisplayObject(
                content: .clip(characterId),
                timeline: button.stateTimeline,
                frameCount: SWFButton.stateLabels.count
            )
            node.isButton = true
            node.isPlaying = false
            node.clipActions = button.clipActions
            return node
        case .shape:
            return SWFDisplayObject(content: .shape(characterId))
        case .staticText:
            return SWFDisplayObject(content: .staticText(characterId))
        case let .editText(text):
            let node = SWFDisplayObject(content: .editText(characterId))
            node.object.prototype = prototypes.textField
            node.object.typeOverride = nil
            if !text.variableName.isEmpty {
                node.object.define(.string(text.variableName), for: "variable")
            }
            return node
        default:
            return nil
        }
    }
}

extension SWFMovieRuntime {
    /// Shape triangles for pointer hits, tessellated on the first hit of each shape.
    nonisolated final class HitMeshes {
        let cache = SWFShapeCache()
    }
}
