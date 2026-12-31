public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// What the world adapters use of `HeadTrackingCoordinator`.
public protocol HeadTrackingPort: AnyObject {
    func setHeadTracking(_ enabled: Bool, for actor: ReferenceKey)
    /// Holds `target` in a slot, for `seconds` or until it is cleared.
    func setLook(
        _ target: ReferenceKey, in slot: HeadLookSlot, for actor: ReferenceKey, seconds: Float?
    )
    /// Empties a slot. The old target becomes the default target for the hold time.
    func clearLook(_ slot: HeadLookSlot, for actor: ReferenceKey)
    /// The target the actor looks at when every slot is empty; nil clears it.
    func setDefaultLookTarget(_ target: ReferenceKey?, for actor: ReferenceKey)
    /// Whether the actor may pick a new default target: no hold runs, and at most the script
    /// slot is in use.
    func picksDefaultTarget(_ actor: ReferenceKey) -> Bool
    func defaultLookTarget(of actor: ReferenceKey) -> ReferenceKey?
    /// The actors whose talk with the player ended since the last call.
    func takeEndedTalks() -> Set<ReferenceKey>
    /// Whether the scene action `actor` runs lets its body turn to its look target.
    func setSceneFacing(_ turns: Bool, for actor: ReferenceKey)
    var isEnabled: Bool { get set }
    /// The actor's graph says that its look target is out of the head's reach.
    func isLookOutOfRange(for actor: ReferenceKey) -> Bool
    /// The actor's head has a target now; a point on its path does not count.
    func hasLookTarget(_ actor: ReferenceKey) -> Bool
    /// Whether the actor's body may turn to `target` now.
    func bodyMayTurn(_ actor: ReferenceKey, to target: ReferenceKey) -> Bool
    /// A look with pathing holds the actor's body, so nothing else may turn it.
    func holdsBody(_ actor: ReferenceKey) -> Bool
    /// The actor's dialogue target is the player, as during a greeting.
    func talksWithPlayer(_ actor: ReferenceKey) -> Bool
    func tick(deltaTime: Float)
}

/// The default arguments a protocol requirement cannot carry.
extension HeadTrackingPort {
    public func setLook(
        _ target: ReferenceKey, in slot: HeadLookSlot, for actor: ReferenceKey
    ) {
        setLook(target, in: slot, for: actor, seconds: nil)
    }
}
