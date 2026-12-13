// Which quest fills in a book's text tokens: the quest of the alias that holds the placed
// book, or for a carried book, of an alias reference with the same base.

import OpenSkyFormatsESM
import OpenSkyMenus
import OpenSkyWorldState
import Testing

struct BookQuestTextTests {
    private let placed = ReferenceKey.plugin(name: "test.esm", objectID: 0x900)
    private let other = ReferenceKey.plugin(name: "test.esm", objectID: 0x901)
    private let quest = FormID(0x100)

    @Test func aPlacedBookTakesTheQuestOfItsOwnAlias() {
        let owners = [placed: quest]
        #expect(BookQuestText.ownerQuest(
            reference: placed, item: FormID(0x50), owners: owners, base: { _ in nil }
        ) == quest)
        #expect(BookQuestText.ownerQuest(
            reference: other, item: FormID(0x50), owners: owners, base: { _ in FormID(0x50) }
        ) == nil)
    }

    @Test func aCarriedBookMatchesAnAliasReferenceByBase() {
        let owners = [placed: quest]
        #expect(BookQuestText.ownerQuest(
            reference: nil, item: FormID(0x50), owners: owners, base: { _ in FormID(0x50) }
        ) == quest)
        #expect(BookQuestText.ownerQuest(
            reference: nil, item: FormID(0x51), owners: owners, base: { _ in FormID(0x50) }
        ) == nil)
    }
}
