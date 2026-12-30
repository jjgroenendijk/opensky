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
    /// Travels to the selected marker, for the player or for `Game.FastTravel`.
    func travelToSelected(byScript: Bool)
    /// One frame of the world map's camera, in real time.
    func advanceView(now: Double)
    /// The button that turns the world map with the mouse went down or up.
    func holdTurn(_ held: Bool)
    /// The gamepad's right stick, which turns the world map.
    func steer(_ stick: SIMD2<Float>)
    /// The gamepad's left stick. True when it moves the world map's cursor.
    func pushCursor(_ stick: SIMD2<Float>, aspectRatio: Float) -> Bool
    /// Where the left stick moved the cursor in the last frame, -1 to 1 from the middle.
    var steeredCursor: SIMD2<Float>? { get }
    /// Turns the world map by degrees, to the right and down.
    func turn(yaw: Float, pitch: Float)
    /// Zoom input: wheel events or how far the triggers are pulled, positive in.
    func zoom(steps: Float, gamepad: Bool)
}

/// The default arguments a protocol requirement cannot carry.
extension MapMenuPort {
    @discardableResult public func open() -> Bool {
        open(nil, focus: nil)
    }
}
