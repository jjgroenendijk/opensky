public import OpenSkyFormatsESM
public import OpenSkyMenusInterface

/// What the world adapters use of `MapMenuCoordinator`.
public protocol MapMenuPort: AnyObject {
    func addToMap(_ key: ReferenceKey, allowFastTravel: Bool)
    var camera: WorldMapCamera? { get }
    var localCamera: LocalMapCamera? { get }
    func canTravel(to key: ReferenceKey) -> Bool
    func close()
    var fastTravelEnabled: Bool { get set }
    /// The saved state of another game is in place; `indoors` when it puts the player inside.
    func gameLoaded(indoors: Bool)
    func isVisible(_ key: ReferenceKey) -> Bool
    var mode: MapMenuMode? { get }
    @discardableResult func open(_ requested: MapMenuMode?, focus: SIMD3<Float>?) -> Bool
    func placePlayerMarker()
    func recentre()
    func route(_ event: MenuInputEvent)
    @discardableResult func select(key: ReferenceKey) -> Bool
    @discardableResult func showQuestTarget(quest: FormID?, objective: UInt16?) -> Bool
    var snapshot: MapMenuSnapshot { get }
    func tick()
    func toggleMode()
    func travelToSelected()
    /// Zoom input: wheel steps or a gamepad's per-frame zoom, positive in.
    func zoom(steps: Float, gamepad: Bool, frameTime: Float)
}

/// The default arguments a protocol requirement cannot carry.
extension MapMenuPort {
    @discardableResult public func open() -> Bool {
        open(nil, focus: nil)
    }
}

extension MapMenuPort {
    /// A wheel step, which carries no frame time.
    public func zoom(steps: Float, gamepad: Bool) {
        zoom(steps: steps, gamepad: gamepad, frameTime: 1 / 60)
    }
}
