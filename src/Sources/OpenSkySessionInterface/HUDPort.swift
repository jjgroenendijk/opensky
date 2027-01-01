public import OpenSkyGameData
public import OpenSkyMenusInterface
public import OpenSkyWorldInterface

/// What the world adapters use of `HUDCoordinator`.
public protocol HUDPort: AnyObject, MenuLayerOwner {
    var effectivePrompt: String? { get }
    var interactionTarget: InteractionTarget? { get }
    var isActivateLocked: Bool { get }
    var isCartMode: Bool { get }
    var isLoaded: Bool { get }
    var playerSetMarker: SIMD3<Float>? { get }
    func publishMeters(_ meters: ActorValues, enemy: HUDEnemyHealth?)
    func setCartMode(_ enabled: Bool)
    func setCovered(_ covered: Bool)
    var isUnderTitle: Bool { get }
    func setUnderTitle(_ underTitle: Bool)
    func setHelpMessage(_ text: String?)
    var shownHelpMessage: String? { get }
    func showNotification(_ text: String)
    func showNotice(_ text: String, sound: String)
    /// The red look of a cast at a bad place.
    var shownAlert: Bool { get }
    var shownBigNotices: [HUDBigNotice] { get }
    var shownCompassMarkers: [HUDCompassMarker] { get }
    var shownFloatingMarkers: [HUDFloatingMarker] { get }
    var shownModes: [HUDMode] { get }
    var shownNotifications: [String] { get }
    var shownSneakEye: Int? { get }
    func shows(_ clip: HUDModeClip) -> Bool
    func tick(now: Double)
    func update(_ change: (inout HUDSettings) -> Void)
    func updatePlayerSetMarker(_ position: SIMD3<Float>?)
    func updateCompassLocations(_ locations: [CompassLocation])
    func updateQuestTargets(_ targets: [QuestCompassTarget])
    func updateTarget(_ target: InteractionTarget?)
}
