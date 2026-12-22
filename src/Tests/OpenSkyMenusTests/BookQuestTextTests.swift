// Which quest fills in a book's text tokens: the quest bound to the placed reference, or the
// one the carried copy keeps.

import OpenSkyFormatsESM
import OpenSkyInventoryInterface
import OpenSkyMenus
import Testing

struct BookQuestTextTests {
    private static let book = FormID(0x50)

    private static func copy(quest: UInt32) -> ItemCopy {
        var copy = ItemCopy()
        copy.questText = ItemQuestText(message: nil, quest: FormID(quest), run: 1)
        return copy
    }

    private static func owner(reference: FormID? = nil, copy: ItemCopy? = nil) -> FormID? {
        BookTextSource(item: book, reference: reference, copy: copy).ownerQuest(
            placed: { $0 == FormID(0x900) ? FormID(0x100) : nil },
            held: { $0 == book ? Self.copy(quest: 0x300) : nil }
        )
    }

    @Test func aPlacedBookTakesTheQuestOfItsOwnReference() {
        #expect(Self.owner(reference: FormID(0x900)) == FormID(0x100))
        #expect(Self.owner(reference: FormID(0x901)) == nil)
    }

    /// Two copies of one book, bound to two quests, and a plain one.
    @Test func eachCopyOfABookKeepsItsOwnQuest() {
        #expect(Self.owner(copy: Self.copy(quest: 0x100)) == FormID(0x100))
        #expect(Self.owner(copy: Self.copy(quest: 0x200)) == FormID(0x200))
        #expect(Self.owner(copy: .plain) == nil)
    }

    @Test func anItemWithNoRowTakesTheFirstHeldCopy() {
        #expect(Self.owner() == FormID(0x300))
    }
}
