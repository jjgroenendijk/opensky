public import OpenSkyFormatsESM
public import OpenSkyRenderCore
import OpenSkyRendering
public import OpenSkyWorldInterface

/// What the world adapters use of `MountCoordinator`.
public protocol MountPort: AnyObject {
    associatedtype RiddenDragonOrders: RiddenDragonOrdersPort
    associatedtype PlayerMountDrive: PlayerMountDrivePort
    var dragonOrders: RiddenDragonOrders { get }
    var lockIsToggle: Bool { get }
    var drive: PlayerMountDrive? { get }
    var isActive: Bool { get }
    var lastMount: ReferenceKey? { get }
    /// Whether the player's getting on or off holds the death of `key`.
    func holdsDeath(of key: ReferenceKey) -> Bool
    func orderDragon(_ order: DragonFlightOrder) -> [MountCommand]
    var phase: MountPhase { get }
    func switchDragonTarget(forward: Bool) -> Bool
    func advance(
        input: CameraInput,
        cameraYaw: Float,
        weaponDrawn: Bool,
        world stepWorld: MountStepWorld
    ) -> [MountCommand]
    /// Ends the pair of a mount or dismount clip that has stopped.
    func advancePair() -> [MountCommand]
    func dismount() -> [MountCommand]
    /// Takes the player off at once, as it falls.
    func fallOff() -> [MountCommand]
    func handleRiderEvents(_ names: [String]) -> [MountCommand]
    @discardableResult func mount(_ key: ReferenceKey) -> [MountCommand]
    /// The ride as a save keeps it; nil on foot.
    func savedRide() -> SavedRide?
    /// Puts the player of a loaded save in the saddle. Nil while that cannot be done yet.
    func resume(
        _ ride: SavedRide, on kind: MountKind, saddleBone: String, isStolen: Bool
    ) -> [MountCommand]?
    /// Ends the ride at once, for a new or a loaded game, and names the mount.
    func reset() -> ReferenceKey?
    var ridesStolenMount: Bool { get }
    var settings: MountSettings { get }
}

extension MountPort {
    public func allowRiddenHorseSprint(_ allowed: Bool) {
        drive?.bridge.isSprintAllowed = allowed
    }
}
