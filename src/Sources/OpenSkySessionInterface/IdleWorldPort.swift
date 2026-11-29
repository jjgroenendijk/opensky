public import OpenSkyFormatsESM

/// What the world adapters use of `IdleWorldAdapter`.
public protocol IdleWorldPort: AnyObject {
    var idles: any IdlePort { get }
    /// Runs the furniture action a graph event or a clip trigger of `actor` asks for.
    func handleFurnitureEvent(_ name: String, from actor: ReferenceKey)
}
