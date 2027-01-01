// One box at a time, answers carry the MESG index, and a button has the focus only with
// a gamepad.

@testable import OpenSkyMenus
import OpenSkyMenusInterface
import Testing

struct MessageBoxMenuModelTests {
    private static func question(token: UInt64?) -> MessageBoxRequest {
        MessageBoxRequest(
            text: "Sleep?",
            buttons: [
                MessageBoxButton(index: 0, text: "Yes"),
                MessageBoxButton(index: 2, text: "No")
            ],
            token: token
        )
    }

    @Test func queuesBoxesAndAnswersWithTheOriginalIndex() {
        var model = MessageBoxMenuModel()
        let opened = model.enqueue(Self.question(token: 7), focuses: true)
        #expect(opened)
        let next = MessageBoxRequest(text: "Hi", buttons: [], token: nil)
        let openedNext = model.enqueue(next, focuses: true)
        #expect(!openedNext)
        model.moveSelection(by: 1)
        let answer = model.accept(focusesNext: true)
        #expect(answer == MessageBoxAnswer(token: 7, buttonIndex: 2))
        #expect(model.current?.text == "Hi")
        #expect(model.current?.buttons == [MessageBoxButton(index: 0, text: "OK")])
        let last = model.accept(focusesNext: true)
        #expect(last == MessageBoxAnswer(token: nil, buttonIndex: 0))
        #expect(!model.isOpen)
    }

    @Test func theFocusStopsAtBothEnds() {
        var model = MessageBoxMenuModel()
        model.enqueue(Self.question(token: 1), focuses: true)
        model.moveSelection(by: -1)
        #expect(model.selection == 0)
        model.moveSelection(by: 1)
        model.moveSelection(by: 1)
        #expect(model.selection == 1)
    }

    @Test func withoutAFocusOnlyARowCanAnswer() {
        var model = MessageBoxMenuModel()
        model.enqueue(Self.question(token: 1), focuses: false)
        model.moveSelection(by: 1)
        #expect(model.selection == nil)
        let accepted = model.accept(focusesNext: false)
        #expect(accepted == nil)
        let missing = model.choose(row: 2, focusesNext: false)
        #expect(missing == nil)
        let clicked = model.choose(row: 1, focusesNext: false)
        #expect(clicked == MessageBoxAnswer(token: 1, buttonIndex: 2))
    }

    /// The movie skips a label of one space, and counts it in `buttonPress`.
    @Test func aHiddenButtonIsSentAsASpace() {
        #expect(Self.question(token: nil).labels == ["Yes", " ", "No"])
        let hidden = MessageBoxRequest(
            text: "", buttons: [MessageBoxButton(index: 2, text: "OK")], token: nil
        )
        #expect(hidden.labels == [" ", " ", "OK"])
    }
}
