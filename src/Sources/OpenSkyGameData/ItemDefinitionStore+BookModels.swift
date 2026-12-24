// The 3D model of each book: the `STAT` its `INAM` names. Only those statics decode.
// See docs/skyrim/ui/books.md#the-model.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM

nonisolated extension ItemDefinitionStore {
    static func bookModelPaths(
        _ books: [UInt32: Book], in loadOrder: LoadOrderPlugins
    ) -> [UInt32: String] {
        BookModels.paths(books, in: loadOrder)
    }

    /// What the book menu shows. A book without inventory art names a model that the vanilla
    /// archives do not hold.
    public func bookMenuModel(of item: FormID) -> String? {
        guard let book = books[item.rawValue] else { return nil }
        return book.inventoryArt == nil
            ? #"Clutter\Books\Book01\Character Assets\Book01.nif"# : bookModels[item.rawValue]
    }
}

extension ItemDefinitionStore {
    /// The book models, read from the statics the books name.
    nonisolated enum BookModels {}
}

nonisolated extension ItemDefinitionStore.BookModels {
    static func paths(_ books: [UInt32: Book], in loadOrder: LoadOrderPlugins) -> [UInt32: String] {
        let wanted = Set(books.values.compactMap { $0.inventoryArt?.rawValue })
        guard !wanted.isEmpty else { return [:] }
        var skipped = SkippedRecords()
        let statics: [UInt32: String] = loadOrder.indexRecords(of: "STAT", skipped: &skipped) {
            wanted.contains($0.formID) ? try StaticObject(record: $0).model?.path : nil
        }
        return books.compactMapValues { book in
            book.inventoryArt.flatMap { statics[$0.rawValue] }
        }
    }
}
