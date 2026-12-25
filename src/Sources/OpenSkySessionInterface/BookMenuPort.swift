public import OpenSkyFormatsESM
public import OpenSkyInventoryInterface
public import OpenSkyMenusInterface

/// What the world adapters use of `BookMenuCoordinator`.
public protocol BookMenuPort: AnyObject {
    func isBook(_ item: FormID) -> Bool
    /// `copy` is the copy of the menu row the book was opened from, and `start` is where
    /// its 3D model glides in from.
    @discardableResult
    func open(
        item: FormID, takeOffer: BookTakeOffer?, copy: ItemCopy?, start: BookGlideStart
    ) -> Bool
    /// Uses a spell tome from a menu's list, which opens no book. A tome of a new spell
    /// leaves `holder`. False for any other book.
    func readTome(_ item: FormID, from holder: InventoryHolder) -> Bool
    /// The 3D book's state; nil while none shows.
    var bookModelReadout: BookModelReadout? { get }
}

/// The default arguments a protocol requirement cannot carry.
extension BookMenuPort {
    @discardableResult
    public func open(item: FormID) -> Bool {
        open(item: item, takeOffer: nil, copy: nil, start: .noPreview)
    }
}
