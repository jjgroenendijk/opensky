public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// What the world adapters use of `MountWorldAdapter`.
public protocol MountWorldPort: AnyObject {
    func dismount(_ actor: ReferenceKey) -> Bool
    /// Ends every ride at once, of the player and of others, for a new or a loaded game.
    func endRides()
    var flyingMounts: Set<ReferenceKey> { get }
    /// The player's dragon while it flies a world-map fast travel.
    var fastTravellingMounts: Set<ReferenceKey> { get }
    /// A world-map fast travel while riding a dragon in the air. False when the player
    /// rides no flying dragon, so the teleport runs.
    func flyToMarker(_ destination: SIMD3<Float>) -> Bool
    /// The actor the player rides now, or nil.
    var riddenMount: ReferenceKey? { get }
    func mountOnActivation(_ key: ReferenceKey) -> Bool
    func promptLabel(for key: ReferenceKey) -> String?
    func hidesPrompt(for key: ReferenceKey) -> Bool
    func run(_ commands: [MountCommand])
}
