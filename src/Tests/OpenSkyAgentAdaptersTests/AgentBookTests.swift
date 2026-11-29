// `debug book` needs the item data, opens only a book, and fails while a book is open.

import Foundation
@testable import OpenSkyAgentAdapters
import OpenSkyAgentControl
import OpenSkyFormatsESM
import OpenSkySessionTesting
import Testing

@MainActor
struct AgentBookTests {
    private let host = AgentHost()
    private let world: AgentWorldAdapter

    init() {
        world = AgentWorldAdapter(game: host, now: { Date(timeIntervalSinceReferenceDate: 0) })
    }

    /// The error code `debug book` gives for `item`; nil when the book opened.
    private func openCode(_ item: FormID, _ editorID: String) -> AgentErrorCode? {
        do {
            _ = try world.menuReadout.openBook(item, editorID: editorID)
            return nil
        } catch {
            return error.code
        }
    }

    @Test func aBookNeedsTheItemData() {
        do {
            _ = try world.items.itemFormID("Book1")
            Issue.record("an item was found without item data")
        } catch {
            #expect(error.code == .notReady)
        }
    }

    @Test func onlyABookOpensAndOnlyOnce() throws {
        let book = try #require(host.fakeMenuScreens.book as? FakeBookMenuPort)
        let item = FormID(0x10)
        #expect(openCode(item, "Gold") == .notFound)
        book.isBookResult = true
        #expect(openCode(item, "Book1") == .notReady)
        book.openResult = true
        #expect(openCode(item, "Book1") == nil)
        #expect(book.openCalls.map(\.item) == [item, item])
    }
}
