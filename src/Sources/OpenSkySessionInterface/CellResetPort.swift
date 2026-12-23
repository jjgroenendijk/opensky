public import OpenSkyFormatsESM

/// What the world adapters use of `CellResetCoordinator`.
public protocol CellResetPort: AnyObject {
    func flagForReset(_ cell: FormID)
}
