public import OpenSkyFormatsESM
public import OpenSkyWorldState

/// What the world adapters use of `CellResetCoordinator`.
public protocol CellResetPort: AnyObject {
    func flagForReset(_ cell: FormID)

    /// What Papyrus `Reset` does to the contents of a container.
    func resetContents(of entry: RuntimeReferenceEntry)
}
