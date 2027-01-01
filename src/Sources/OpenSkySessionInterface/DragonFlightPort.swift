public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// What the world adapters use of `DragonFlightCoordinator`.
public protocol DragonFlightPort: AnyObject {
    associatedtype DragonFlightState: DragonFlightStatePort
    var flights: [ReferenceKey: DragonFlightState] { get }
    @discardableResult func handle(_ name: String, from actor: ReferenceKey) -> Bool
    var handledEvents: Int { get }
    var landingEvents: [ReferenceKey: String] { get }
    var landingRequests: [ReferenceKey: DragonLandingRequest] { get }
    func order(_ order: DragonFlightOrder, for actor: ReferenceKey)
    var orders: [ReferenceKey: DragonFlightOrder] { get }
    /// Makes the dragon catch `target` in flight, as its package can.
    func orderGrab(of target: ReferenceKey, for actor: ReferenceKey)
    var grabTargets: [ReferenceKey: ReferenceKey] { get }
    func phase(of actor: ReferenceKey) -> DragonFlightPhase
    /// True when the dragon flies, so a death asked for now waits; the attempt is noted.
    func holdsDeath(of actor: ReferenceKey) -> Bool
    func tick(deltaTime: Float)
    /// The dragon starts as one whose 3D has just been attached.
    func startAnew(_ actor: ReferenceKey)
    /// Whether each loaded dragon flies, for a save.
    func savedFlights() -> [ReferenceKey: Bool]
    /// Gives each dragon of a loaded save its flight, once it is loaded.
    func resumeFlights(_ flights: [ReferenceKey: Bool])
}
