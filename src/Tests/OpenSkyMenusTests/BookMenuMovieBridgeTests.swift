// The book movie's page calls over a synthetic runtime: a turn counts only when the
// movie moved its left page, and each page target asks `/BookMenu_mc` for one page.

import Foundation
import OpenSkyFormatsSWF
import OpenSkyFormatsTesting
@testable import OpenSkyMenus
import Testing

@MainActor
private final class BookMovieLog {
    var shown: [AS2Value] = []
    var closes = 0
}

@MainActor
struct BookMenuMovieBridgeTests {
    /// A movie whose `TurnPage` moves the left page while it stays in 0 to `last`.
    private static func movie(last: Int = 4) throws -> (SWFMovieRuntime, BookMovieLog) {
        let runtime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
        let log = BookMovieLog()
        let menu = SWFDisplayObject(content: .clip(nil))
        menu.name = "BookMenu_mc"
        runtime.root.addChild(menu, atDepth: 1)
        menu.object.define(.integer(0), for: "iLeftPageNumber")
        AS2Runtime.method(runtime.runtime, on: menu.object, name: "ShowPageAtOffset") { context in
            log.shown += context.arguments
            return .undefined
        }
        AS2Runtime.method(runtime.runtime, on: runtime.root.object, name: "TurnPage") { context in
            let delta = try Int(context.number(0))
            guard case let .number(page) = menu.object.lookup("iLeftPageNumber")?.property.value
            else { return .boolean(false) }
            let left = Int(page)
            guard (0 ... last).contains(left + delta) else { return .boolean(false) }
            menu.object.define(.integer(left + delta), for: "iLeftPageNumber")
            return .boolean(true)
        }
        AS2Runtime.method(runtime.runtime, on: runtime.root.object, name: "PrepForClose") { _ in
            log.closes += 1
            return .undefined
        }
        return (runtime, log)
    }

    @Test func aBookTurnsTwoPagesAndANoteOne() throws {
        let (runtime, _) = try Self.movie()
        #expect(BookMenuMovieBridge.turnPage(forward: true, isNote: false, runtime: runtime))
        #expect(BookMenuMovieBridge.leftPage(runtime: runtime) == 2)
        #expect(BookMenuMovieBridge.turnPage(forward: false, isNote: true, runtime: runtime))
        #expect(BookMenuMovieBridge.leftPage(runtime: runtime) == 1)
    }

    @Test func aTurnPastTheEndIsNoTurn() throws {
        let (runtime, _) = try Self.movie(last: 1)
        #expect(!BookMenuMovieBridge.turnPage(forward: true, isNote: false, runtime: runtime))
        #expect(!BookMenuMovieBridge.turnPage(forward: false, isNote: false, runtime: runtime))
        #expect(BookMenuMovieBridge.leftPage(runtime: runtime) == 0)
    }

    @Test func eachPageTargetAsksForOnePageAndCloseIsSent() throws {
        let (runtime, log) = try Self.movie()
        BookMenuMovieBridge.showPage(atOffset: 3, runtime: runtime)
        BookMenuMovieBridge.prepareForClose(runtime: runtime)
        #expect(log.shown == [.integer(3)])
        #expect(log.closes == 1)
    }

    @Test func aMovieWithoutTheMenuClipHasNoLeftPage() throws {
        let runtime = try SWFRuntimeFixture.started(tags: [SWFDisplayFixture.showFrameTag])
        #expect(BookMenuMovieBridge.leftPage(runtime: runtime) == nil)
        #expect(!BookMenuMovieBridge.turnPage(forward: true, isNote: false, runtime: runtime))
    }
}
