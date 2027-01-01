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
    /// The player's mount when its race can fly, on the ground too.
    var flyingMounts: Set<ReferenceKey> { get }
    /// An order of the ridden dragon waits, and its flight mark is on.
    var isDragonOrderWaiting: Bool { get }
    var isDragonFlightMarked: Bool { get }
    /// The player is about to make a fast travel: the ridden mount and the last ridden horse
    /// move first, or the rider gets off.
    func takeMountsAlong(on trip: MountTrip)
    /// The last ridden horse goes to the horse marker of the place the player leaves.
    func sendLastHorseToMarker()
    /// An arrest is about to move the player.
    func leaveMountForArrest()
    /// The ridden dragon is in the air and not injured.
    var canDragonTravel: Bool { get }
    /// The actor the player rides now, or nil.
    var riddenMount: ReferenceKey? { get }
    /// The actor the player locked on from a flying mount.
    var riderLockedTarget: ReferenceKey? { get }
    func mountOnActivation(_ key: ReferenceKey) -> Bool
    /// Why the player cannot mount the actor now, or nil when it can.
    func mountRefusal(of key: ReferenceKey) -> MountRefusal?
    func promptLabel(for key: ReferenceKey) -> String?
    func hidesPrompt(for key: ReferenceKey) -> Bool
    func run(_ commands: [MountCommand])
}
