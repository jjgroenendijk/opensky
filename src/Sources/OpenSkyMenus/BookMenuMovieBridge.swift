// The measured AS2 contract of `Interface\book.swf`. `BookMenu.onLoad` registers
// `SetBookText(text, isNote)`, `TurnPage(delta)`, and `PrepForClose` with GameDelegate.
// The movie lays out the pages itself. See docs/skyrim/ui/books.md.

import Foundation
public import OpenSkyFormatsSWF

nonisolated public enum BookMenuMovieBridge: Sendable {
    public static let moviePath = "interface\\book.swf"
    /// The `BookMenu` clip, which holds the page state and `ShowPageAtOffset`.
    static let instancePath = "/BookMenu_mc"

    public static func activate(runtime: SWFMovieRuntime, text: String, isNote: Bool) {
        runtime.registerHostFunction("PlaySound") { _ in .undefined }
        runtime.callMovie("SetBookText", arguments: [.string(text), .boolean(isNote)])
    }

    /// A book turns a spread of two pages; a note turns one. True when the movie moved its
    /// left page, which is when `TurnPage` returns true; its value does not come back
    /// through `GameDelegate`.
    @discardableResult
    static func turnPage(forward: Bool, isNote: Bool, runtime: SWFMovieRuntime) -> Bool {
        let step = isNote ? 1 : 2
        let before = leftPage(runtime: runtime)
        runtime.callMovie("TurnPage", arguments: [.integer(forward ? step : -step)])
        return leftPage(runtime: runtime) != before
    }

    /// Shows only the page `offset` pages after the movie's first page in view, for one
    /// page target.
    public static func showPage(atOffset offset: Int, runtime: SWFMovieRuntime) {
        runtime.callMovie(
            "ShowPageAtOffset", atPath: instancePath, arguments: [.integer(offset)]
        )
    }

    static func prepareForClose(runtime: SWFMovieRuntime) {
        runtime.callMovie("PrepForClose")
    }

    static func leftPage(runtime: SWFMovieRuntime) -> Double? {
        guard
            let node = runtime.node(atPath: instancePath, from: runtime.root),
            case let .number(page) = node.object.lookup("iLeftPageNumber")?.property.value
        else { return nil }
        return page
    }
}
