public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface

/// What the world adapters use of `NPCMovementRuntime`.
public protocol NPCMovementRuntimePort {
    func hasRoom(for actor: ReferenceKey) -> Bool
    func motionFacts() -> [ReferenceKey: ReferenceMotionFacts]
    /// The gait speed of a walking `actor`, its feet, and the waypoints still ahead.
    func pathAhead(of actor: ReferenceKey) -> (speed: Float, points: [SIMD3<Float>])?
    /// The actors whose mover swims now.
    func swimmingActors() -> Set<ReferenceKey>
    func isSwimming(_ actor: ReferenceKey) -> Bool
    /// The actors whose mover stands on no ground now, such as in a fall.
    func airborneActors() -> Set<ReferenceKey>
    /// The band `actor` walks in, or nil when it is not walking.
    func movementBand(of actor: ReferenceKey) -> UpdateBand?
}
