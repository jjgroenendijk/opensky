public import OpenSkyGameData

/// What the world adapters use of `ActorValueCoordinator`.
public protocol ActorValuePort: AnyObject {
    associatedtype ActorValueRuntime: ActorValueRuntimePort
    func advance(delta: Float)
    func bleedoutRefill(share: Float, seconds: Float, on holder: ActorValueHolder) -> Float
    /// What `holder` regains of `kind` in one second now.
    func gainPerSecond(_ kind: ActorValueKind, of holder: ActorValueHolder) -> Float
    func payAttackStamina(_ cost: Float, on holder: ActorValueHolder)
    var runtime: ActorValueRuntime? { get }
}
