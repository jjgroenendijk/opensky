// Focus and keyboard navigation through CLIK. Vanilla movies create
// `FocusHandler` but not `InputDelegate`, so the engine builds the
// `InputDetails` from the movie's own `NavigationCode` constants and hands it to
// `FocusHandler`. A movie's own `Key` listener runs first. Observed, not
// specified: docs/skyrim/ui/as2-input.md.

import Foundation

nonisolated extension SWFMovieRuntime {
    /// Key code to the `gfx.ui.NavigationCode` constant that names it. The
    /// *value* of each constant is read from the movie, so a movie that spells
    /// them differently still works.
    static let navigationConstants: [Int: String] = [
        SWFKeyCode.up: "UP", SWFKeyCode.down: "DOWN",
        SWFKeyCode.left: "LEFT", SWFKeyCode.right: "RIGHT",
        SWFKeyCode.enter: "ENTER", SWFKeyCode.escape: "ESCAPE",
        SWFKeyCode.end: "END", SWFKeyCode.home: "HOME",
        SWFKeyCode.pageUp: "PAGE_UP", SWFKeyCode.pageDown: "PAGE_DOWN",
        SWFKeyCode.tab: "TAB"
    ]

    /// `gfx.ui.NavigationCode`, or nil for a movie without CLIK.
    var navigationCodes: AS2Object? {
        globalPath(["gfx", "ui", "NavigationCode"])
    }

    /// The navigation string a key code maps to, as the movie spells it.
    func navigationEquivalent(forKey code: Int) -> String? {
        guard
            let name = SWFMovieRuntime.navigationConstants[code],
            case let .string(value) = navigationCodes?.lookup(name)?.property.value ?? .undefined
        else {
            return nil
        }
        return value
    }

    /// Whether the movie built CLIK's `InputDelegate`, which listens on `Key` and
    /// sends each key down the focus path itself. Read without the getter, which
    /// would create one.
    var hasLiveInputDelegate: Bool {
        globalPath(["gfx", "managers", "InputDelegate"])?.lookup("_instance")?.property.value
            .objectValue != nil
    }

    /// `gfx.managers.FocusHandler.instance`. The singleton is behind a getter,
    /// so reading it means calling the accessor — and calling it is also what
    /// creates it, which is why this is not a plain property read.
    var focusHandler: AS2Object? {
        guard let handlerClass = globalPath(["gfx", "managers", "FocusHandler"]) else {
            return nil
        }
        return resolve("instance", on: handlerClass).objectValue
    }

    /// Hands a key to the CLIK focus path as `InputDelegate` would have.
    /// `value` is the framework's own spelling of the phase: `keyDown`,
    /// `keyUp`, or `keyHold`.
    @discardableResult
    func routeToFocusHandler(code: Int, value: String) -> Bool {
        HandlerRoutes(owner: self).routeToFocusHandler(code: code, value: value)
    }

    /// Hands a key to the menu's own `handleInput(details, pathToFocus)`. Every
    /// vanilla menu class defines it — `TweenMenuObj`, `StartMenu`,
    /// `gfx.controls.Button`, `Shared.BSScrollingList`, and `FocusHandler` all
    /// carry the same two-argument shape — and it is the entry point Bethesda's
    /// menus expect the host to call, because their own routing forwards down
    /// `pathToFocus` from there.
    @discardableResult
    func routeToMenuHandler(code: Int, value: String) -> Bool {
        HandlerRoutes(owner: self).routeToMenuHandler(code: code, value: value)
    }

    /// The outermost clip that defines `handleInput`, found breadth-first from
    /// the root. The depth cap keeps the search on menu roots: a vanilla menu
    /// clip sits one or two levels below `_root`, while the CLIK controls that
    /// also define `handleInput` sit deeper and are reached by the menu's own
    /// forwarding rather than by the engine.
    var menuInputHandler: SWFDisplayObject? {
        var frontier = root.children.filter(\.isClip)
        var depth = 1
        while !frontier.isEmpty, depth <= SWFMovieRuntime.maximumHandlerDepth {
            if let found = frontier.first(where: { definesHandleInput($0) }) {
                return found
            }
            frontier = frontier.flatMap { $0.children.filter(\.isClip) }
            depth += 1
        }
        return nil
    }

    /// Whether a clip defines `handleInput` as a callable function — the CLIK
    /// routing contract. A holder clip that defines none is skipped both by the
    /// menu-handler search and by the focus-path filter, because the movie's own
    /// `handleInput` forwards down `pathToFocus[0]` and a clip without one drops
    /// the key.
    func definesHandleInput(_ node: SWFDisplayObject) -> Bool {
        node.object.lookup("handleInput")?.property.value.functionValue != nil
    }

    /// The clips between `node` and the focused object, outermost first. Empty
    /// when nothing has focus, which is what a menu that owns its own selection
    /// state expects.
    func focusChain(under node: SWFDisplayObject) -> [SWFDisplayObject] {
        var chain: [SWFDisplayObject] = []
        var current = focusTarget
        var steps = 0
        while let walked = current, walked !== node, steps < SWFDisplayObject.maximumTreeDepth {
            chain.append(walked)
            current = walked.parent
            steps += 1
        }
        return current === node ? chain.reversed() : []
    }

    /// A `gfx.ui.InputDetails`, constructed through the movie's own class so its
    /// field names and defaults come from the movie rather than from here. Falls
    /// back to a plain object carrying the same five fields when the class is
    /// absent, because a component only ever reads them by name.
    func makeInputDetails(code: Int, value: String) -> AS2Value? {
        let navigation = navigationEquivalent(forKey: code)
        let arguments: [AS2Value] = [
            .string("key"), .integer(code), .string(value),
            navigation.map(AS2Value.string) ?? .undefined, .integer(0)
        ]
        if
            let detailsClass = globalPath(["gfx", "ui", "InputDetails"]),
            detailsClass.isFunction
        {
            let constructed = AS2Interpreter.construct(
                in: runtime,
                detailsClass,
                arguments: arguments
            )
            if constructed.objectValue != nil {
                return constructed
            }
        }
        let details = runtime.makeObject()
        details.define(.string("key"), for: "type")
        details.define(.integer(code), for: "code")
        details.define(.string(value), for: "value")
        details.define(navigation.map(AS2Value.string) ?? .undefined, for: "navEquivalent")
        details.define(.integer(0), for: "controllerIdx")
        return .object(details)
    }

    /// Walks a dotted `_global` path without going through the interpreter, for
    /// the framework objects the engine needs by name.
    func globalPath(_ components: [String]) -> AS2Object? {
        components.reduce(AS2Object?.some(runtime.globalObject)) { object, name in
            object?.lookup(name)?.property.value.objectValue
        }
    }

    /// Reads a property that may be an accessor, invoking the getter when it is.
    func resolve(_ name: String, on object: AS2Object) -> AS2Value {
        guard let found = object.lookup(name) else {
            return .undefined
        }
        guard found.property.isVirtual else {
            return found.property.value
        }
        guard let getter = found.property.getter else {
            return .undefined
        }
        return AS2Interpreter.invoke(in: runtime, .object(getter), thisValue: .object(object)).value
    }
}

nonisolated extension AS2Interpreter {
    /// `new constructor(arguments)` from Swift, for the engine-side halves of
    /// the framework protocol.
    static func construct(
        in runtime: AS2Runtime, _ constructor: AS2Object, arguments: [AS2Value] = []
    ) -> AS2Value {
        guard let function = constructor.lookup("prototype") != nil ? constructor : nil else {
            return .undefined
        }
        let instance = AS2Object(
            prototype: function.lookup("prototype")?.property.value.objectValue ?? runtime
                .objectPrototype
        )
        instance.define(
            .object(function), for: "__constructor__", flags: [.dontEnumerate, .dontDelete]
        )
        let result = invoke(
            in: runtime,
            .object(function),
            thisValue: .object(instance),
            arguments: arguments
        )
        return result.value.objectValue.map(AS2Value.object) ?? .object(instance)
    }
}

extension SWFMovieRuntime {
    /// Routes a key to the focus or menu handler.
    nonisolated struct HandlerRoutes {
        let owner: SWFMovieRuntime

        @discardableResult
        func routeToFocusHandler(code: Int, value: String) -> Bool {
            let runtime = owner.runtime
            guard
                let handler = owner.focusHandler,
                let function = handler.lookup("handleInput")?.property.value.functionValue,
                let details = owner.makeInputDetails(code: code, value: value)
            else {
                return false
            }
            owner.markDirty()
            let result = AS2Interpreter.invoke(
                in: runtime,
                .object(function),
                thisValue: .object(handler),
                arguments: [details]
            )
            return runtime.coercion.toBoolean(result.value)
        }

        @discardableResult
        func routeToMenuHandler(code: Int, value: String) -> Bool {
            let runtime = owner.runtime
            guard
                let node = owner.menuInputHandler,
                let function = node.object.lookup("handleInput")?.property.value.functionValue,
                let details = owner.makeInputDetails(code: code, value: value)
            else {
                return false
            }
            owner.markDirty()
            // The path carries only clips that define `handleInput`. Vanilla nests a
            // list under a plain holder clip (`startmenu.swf`:
            // `[MainListHolder, List_mc]`); the movie's own `handleInput` forwards
            // down `pathToFocus[0]`, so an unfiltered path hands it a clip that
            // defines none and the key is dropped.
            let path = runtime.makeArray(
                owner.focusChain(under: node).filter { owner.definesHandleInput($0) }
                    .map { .object($0.object) }
            )
            let result = AS2Interpreter.invoke(
                in: runtime,
                .object(function),
                thisValue: .object(node.object),
                arguments: [details, .object(path)]
            )
            return runtime.coercion.toBoolean(result.value)
        }
    }
}
