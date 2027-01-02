public import OpenSkyFormatsESM
public import OpenSkyPhysics
public import OpenSkyWorldInterface
public import OpenSkyWorldState

/// What the world adapters use of `VehicleCoordinator`.
public protocol VehiclePort: AnyObject {
    associatedtype VehicleCore: VehicleCorePort
    var core: VehicleCore { get }
    @discardableResult func board(_ rider: ReferenceKey, on vehicle: ReferenceKey) -> Bool
    var lastPoses: [ReferenceKey: ReferenceTransformOverride] { get }
    var playersLastMount: ReferenceKey? { get }
    /// The horse a loaded save says the player rode last.
    func resumeLastMount(_ horse: ReferenceKey?)
    @discardableResult func seat(
        _ rider: ReferenceKey, on horse: ReferenceKey, bone: String, recordsLastMount: Bool
    ) -> Bool

    func advance(dt: Float) -> [VehicleCommand]
    func animationEvent(_ name: String, from actor: ReferenceKey) -> [VehicleCommand]
    func detach(_ follower: ReferenceKey, standing: Bool) -> [VehicleCommand]
    func setVehicle(_ rider: ReferenceKey, vehicle: ReferenceKey?) -> [VehicleCommand]
    /// The paired clip that takes a rider on or off its mount places it from now on.
    func followClip(_ rider: ReferenceKey, on mount: ReferenceKey)
    /// Ends the ride where the rider's body is now.
    func getOff(_ rider: ReferenceKey) -> [VehicleCommand]
    func tow(_ cart: ReferenceKey, by horse: ReferenceKey) -> [VehicleCommand]
    func reset()
    /// A towed cart's collision where its bodies are now.
    func cartShapes(of cart: ReferenceKey) -> [StaticCollisionShape]
}

/// The default arguments a protocol requirement cannot carry.
extension VehiclePort {
    @discardableResult public func detach(_ follower: ReferenceKey) -> [VehicleCommand] {
        detach(follower, standing: false)
    }

    @discardableResult public func seat(
        _ rider: ReferenceKey, on horse: ReferenceKey, bone: String
    ) -> Bool {
        seat(rider, on: horse, bone: bone, recordsLastMount: true)
    }
}
