public import OpenSkyFormatsESM
public import OpenSkyMagicInterface

/// What the world adapters use of `HazardCoordinator`.
public protocol HazardPort: AnyObject {
    associatedtype HazardRuntime: HazardRuntimePort
    var runtime: HazardRuntime { get }
    @discardableResult func spawn(_ placement: HazardPlacement) -> Bool
    /// Ends the hazards a magic effect made.
    func end(madeBy maker: HazardMaker)
    /// Drops the hazard `id` at once.
    func remove(_ id: ReferenceKey)
}
