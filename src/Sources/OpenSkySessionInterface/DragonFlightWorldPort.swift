public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// What the world adapters use of `DragonFlightWorldAdapter`.
public protocol DragonFlightWorldPort: AnyObject {
    func actorFliesPackages(_ actor: ReferenceKey) -> Bool
    var flyingStates: [ReferenceKey: Int32] { get }
    func isFlying(_ actor: ReferenceKey) -> Bool
    /// The flight of an actor in the air, or nil.
    func flightMotion(of actor: ReferenceKey) -> DragonFlightMotion?
}
