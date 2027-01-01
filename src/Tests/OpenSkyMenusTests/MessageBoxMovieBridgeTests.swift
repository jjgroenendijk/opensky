// The message box movie bridge: what the engine sends for one box, and the
// button the movie reports.

import Foundation
import OpenSkyFormatsSWF
@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

@MainActor
struct MessageBoxMovieBridgeTests {
    @Test func aBoxSendsItsTextButtonsAndCancelRule() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let log = MenuMovieCallLog(runtime: runtime, names: [
            "setMessageText", "setIsVertical", "setIsCancellable", "setButtons"
        ])
        let request = MessageBoxRequest(
            text: "Take the blessing?",
            buttons: [
                MessageBoxButton(index: 0, text: "Yes"), MessageBoxButton(index: 2, text: "No")
            ],
            token: 7
        )
        MessageBoxMovieBridge.publish(request, focuses: false, runtime: runtime)
        #expect(log.names == ["setMessageText", "setIsVertical", "setIsCancellable", "setButtons"])
        let text = log.arguments(of: "setMessageText")?.first
        #expect(text == .string("Take the blessing?"))
        #expect(log.arguments(of: "setIsVertical") == [.boolean(false)])
        #expect(log.arguments(of: "setIsCancellable") == [.boolean(false), .integer(-1)])
        #expect(log.arguments(of: "setButtons")
            == [.boolean(false), .string("Yes"), .string(" "), .string("No")])
    }

    @Test func aClickedButtonReportsItsRow() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        let rows = MenuMovieEventLog<Int>()
        MessageBoxMovieBridge.prepare(runtime: runtime) { rows.append($0) }
        runtime.callHost("buttonPress", arguments: [.number(1)])
        runtime.callHost("buttonPress", arguments: [.string("x")])
        #expect(rows.events == [1])
    }
}

extension MessageBoxMovieBridgeTests {
    /// The movie's key listener sees the capital's code and the typed character, then the
    /// release.
    @Test func aLetterKeyGoesDownAndUp() throws {
        let runtime = try MenuMovieCallLog.emptyRuntime()
        MessageBoxMovieBridge.press(letter: "y", runtime: runtime)
        #expect(!runtime.input.isDown(89), "it is up again")
        #expect(runtime.input.lastKeyAscii == 121)
        MessageBoxMovieBridge.press(letter: "é", runtime: runtime)
        #expect(runtime.input.lastKeyAscii == 121, "a letter outside ASCII is not sent")
    }
}
