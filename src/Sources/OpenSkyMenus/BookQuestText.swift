// Which quest fills in a book's text tokens, such as `<Alias=Name>`: the quest a quest alias
// bound to the book's reference. The game also keeps it on an inventory entry; OpenSky
// matches a carried book by base instead. See docs/skyrim/ui/books.md#the-text-the-movie-gets.

public import OpenSkyFormatsESM

nonisolated public enum BookQuestText {
    /// The quest bound to the book. A book read where it lies is its own reference; a
    /// carried book matches a bound reference with the same base. Nil keeps the text as
    /// written.
    public static func ownerQuest(
        reference: ReferenceKey?,
        item: FormID,
        owners: [ReferenceKey: FormID],
        base: (ReferenceKey) -> FormID?
    ) -> FormID? {
        if let reference {
            return owners[reference]
        }
        return owners.sorted { $0.value.rawValue < $1.value.rawValue }
            .first { base($0.key) == item }?.value
    }
}
