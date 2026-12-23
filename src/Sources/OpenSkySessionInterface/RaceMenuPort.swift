public import OpenSkyMenusInterface

/// What the world adapters use of `RaceMenuCoordinator`.
public protocol RaceMenuPort: AnyObject {
    func tick(now: Double)
    var isOpen: Bool { get }
    var isZoomedIn: Bool { get }
    /// Done was confirmed: the camera glides back, then calls `finishClosing`.
    var isClosing: Bool { get }
    /// Counts the race and sex changes that reloaded the player's model.
    var modelReloads: Int { get }
    func finishClosing()
    @discardableResult func open(limited: Bool) -> Bool
    func route(_ event: MenuPointerEvent)
    func route(_ event: MenuInputEvent)
    var snapshot: RaceMenuSnapshot { get }
    func type(_ text: String) -> Bool
}
