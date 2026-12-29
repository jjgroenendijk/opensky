public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// What the world adapters use of `MountWorldAdapter`.
public protocol MountWorldPort: AnyObject {
    func dismount(_ actor: ReferenceKey) -> Bool
    /// Takes the player off at once, as it falls.
    func fallOff()
    /// Ends every ride at once, of the player and of others, for a new or a loaded game.
    func endRides()
    /// What the player rides and its last ridden horse, as a save keeps them.
    func savedRide() -> SavedRide?
    /// Gives the player the ride of a loaded save once it can be taken, after `endRides()`.
    func resumeRide(_ ride: SavedRide?)
    var flyingMounts: Set<ReferenceKey> { get }
    /// The player's dragon while it flies a world-map fast travel.
    var fastTravellingMounts: Set<ReferenceKey> { get }
    /// A world-map fast travel while riding a dragon in the air. False when the player
    /// rides no flying dragon, so the teleport runs.
    func flyToMarker(_ destination: SIMD3<Float>) -> Bool
    /// The actor the player rides now, or nil.
    var riddenMount: ReferenceKey? { get }
    /// The actor the player locked on from a flying mount.
    var riderLockedTarget: ReferenceKey? { get }
    func mountOnActivation(_ key: ReferenceKey) -> Bool
    func promptLabel(for key: ReferenceKey) -> String?
    func hidesPrompt(for key: ReferenceKey) -> Bool
    func run(_ commands: [MountCommand])
}
