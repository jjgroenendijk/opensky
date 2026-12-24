public import OpenSkyFormatsESM
public import OpenSkyMenusInterface

/// What the world adapters use of `GiftMenuCoordinator`.
public protocol GiftMenuPort: AnyObject {
    @discardableResult func open(actor: ReferenceKey, request: GiftMenuRequest) -> Bool
    /// The token a script waits on until the menu closes; nil when no menu opened.
    func openForScript(actor: ReferenceKey, request: GiftMenuRequest) -> UInt64?
}
