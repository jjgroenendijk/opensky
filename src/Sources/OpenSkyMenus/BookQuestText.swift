// Which quest fills in a book's text tokens, such as `<Alias=Name>`: the quest a quest alias
// bound to the book. The data is on the placed reference, or on the carried copy.
// See docs/skyrim/ui/books.md#the-text-the-movie-gets.

public import OpenSkyFormatsESM
public import OpenSkyInventoryInterface

/// Which book is read: the reference where it lies, or the copy of a menu row.
nonisolated public struct BookTextSource: Equatable, Sendable {
    public let item: FormID
    public let reference: FormID?
    /// Nil when the reader names only the item.
    public let copy: ItemCopy?

    public init(item: FormID, reference: FormID?, copy: ItemCopy?) {
        self.item = item
        self.reference = reference
        self.copy = copy
    }

    /// The quest bound to the book, or nil, which keeps the text as written. `placed` gives
    /// the quest of a reference, and `held` the first copy the player carries of an item.
    public func ownerQuest(
        placed: (FormID) -> FormID?, held: (FormID) -> ItemCopy?
    ) -> FormID? {
        if let reference {
            return placed(reference)
        }
        return (copy ?? held(item))?.questText?.quest
    }
}
