// The measured AS2 contract of `Interface\messagebox.swf`. The movie registers
// `setMessageText`, `setButtons`, `setIsVertical`, and `setIsCancellable`, and
// calls `buttonPress([index])` when a button is clicked.
// See docs/skyrim/ui/messages.md#message-boxes.

import Foundation
import OpenSkyFormatsSWF
import OpenSkyMenusInterface

nonisolated enum MessageBoxMovieBridge: Sendable {
    static let moviePath = "interface\\messagebox.swf"
    static let menuPath = "/MessageMenu"
    static let sinkHostFunctions = ["PlaySound", "myLog"]

    /// `buttonPress` carries the button's position among the labels sent, its `MESG` index.
    static func prepare(
        runtime: SWFMovieRuntime,
        onButton: @escaping @MainActor @Sendable (Int) -> Void
    ) {
        for name in sinkHostFunctions {
            runtime.registerHostFunction(name) { _ in .undefined }
        }
        runtime.registerHostFunction("buttonPress") { call in
            guard case let .number(index)? = call.arguments.first, index.isFinite else {
                return .undefined
            }
            MainActor.assumeIsolated { onButton(Int(index)) }
            return .undefined
        }
    }

    static func activate(runtime: SWFMovieRuntime) {
        runtime.callMovie(
            "SetPlatform",
            atPath: menuPath,
            arguments: [.number(SystemMenuMovieBridge.pcPlatform), .boolean(false)]
        )
    }

    /// Sends one box. Its buttons are always in a row, and no key cancels it.
    static func publish(_ request: MessageBoxRequest, focuses: Bool, runtime: SWFMovieRuntime) {
        runtime.callMovie("setMessageText", arguments: [.string(request.text), .boolean(false)])
        runtime.callMovie("setIsVertical", arguments: [.boolean(false)])
        runtime.callMovie("setIsCancellable", arguments: [.boolean(false), .integer(-1)])
        runtime.callMovie(
            "setButtons",
            arguments: [.boolean(focuses)] + request.labels.map { .string($0) }
        )
    }

    /// Sends a letter key. The movie answers "Yes" to Y, "No" to N, and "Yes to All" to A.
    static func press(letter: Character, runtime: SWFMovieRuntime) {
        guard
            let ascii = letter.asciiValue,
            let code = letter.uppercased().first?.asciiValue else { return }
        _ = runtime.handle(.keyDown(code: Int(code), ascii: Int(ascii)))
        _ = runtime.handle(.keyUp(code: Int(code)))
    }

    /// Moves the movie's focus to the button at `row`, which draws its highlight.
    static func highlight(row: Int, runtime: SWFMovieRuntime) {
        guard
            let menu = runtime.node(atPath: menuPath, from: runtime.root),
            let buttons = menu.object.lookup("MessageButtons")?.property.value.objectValue,
            buttons.elements.indices.contains(row)
        else { return }
        runtime.focus(SWFDisplayObject.resolve(buttons.elements[row].objectValue))
    }
}
