public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// What the world adapters use of `RiddenDragonOrders`.
public protocol RiddenDragonOrdersPort {
    var breath: DragonBreathPhase { get set }
    var breathCooldown: Float { get }
    var isAttacking: Bool { get set }
    var landingRequested: Bool { get }
    var lockedTarget: ReferenceKey? { get }
    var lockCandidates: [ReferenceKey] { get }
    var switchedTarget: ReferenceKey? { get }
    /// The order that waits for the travel point.
    var waitingOrder: RiddenDragonOrder? { get }
    /// The dragon flies to the orbit marker by itself.
    var isFlightMarked: Bool { get }
    /// Seconds before a landing may be ordered again after a cancel.
    var landTimer: Float { get }
    var travelPoint: SIMD3<Float> { get }
    /// The point the dragon circles without an order.
    var orbitMarker: SIMD3<Float>? { get }
}
