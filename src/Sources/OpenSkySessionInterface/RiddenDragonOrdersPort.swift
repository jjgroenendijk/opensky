public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// What the world adapters use of `RiddenDragonOrders`.
public protocol RiddenDragonOrdersPort {
    var breath: DragonBreathPhase { get set }
    var breathCooldown: Float { get }
    var isAttacking: Bool { get set }
    var landingRequested: Bool { get set }
    var lockedTarget: ReferenceKey? { get }
    var lockCandidates: [ReferenceKey] { get }
    var switchedTarget: ReferenceKey? { get }
    /// The dragon flies a world-map fast travel now.
    var isFastTravelling: Bool { get }
    /// Seconds before a landing may be ordered again after a cancel.
    var landTimer: Float { get }
    /// The trip's stage name and the point the dragon circles, while it travels.
    var tripStage: String? { get }
    var tripPoint: SIMD3<Float>? { get }
}
