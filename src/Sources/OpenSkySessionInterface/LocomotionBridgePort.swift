public import OpenSkyBehavior
public import OpenSkyWorldInterface

/// What the world adapters use of `LocomotionBridge`.
public protocol LocomotionBridgePort: AnyObject {
    associatedtype ActorStateGraphInputs: ActorStateGraphInputsPort
    associatedtype LocomotionStatus: LocomotionStatusPort
    var actorState: ActorStateGraphInputs { get set }
    var footIk: Bool { get set }
    var graph: BehaviorGraphInstance? { get }
    var isRunAllowed: Bool { get set }
    /// A held item heavier than the grab limit; it stops running like over-encumbrance.
    var isCarryingHeavyItem: Bool { get set }
    var isSprintAllowed: Bool { get set }
    /// The player's `WaterWalking` is not 0: it stands on water and never swims.
    var walksOnWater: Bool { get }
    /// A look target that replaces the view's, such as the race menu's head look.
    var lookTargetOverride: SIMD3<Float>? { get set }
    @discardableResult func drainMountEvents() -> [String]
    var pose: SkinnedPoseBuffer { get }
    func raise(_ name: String)
    @discardableResult func raiseGraphEvent(named name: String) -> Bool
    func restartGraphs()
    var status: LocomotionStatus { get }
    func write(_ value: BehaviorVariableValue, to name: String)
    /// A real variable of the third-person graph; nil when it has none.
    func realVariable(named name: String) -> Float?
    /// Steps the graphs on the real frame time while a pausing menu animates the player.
    func advanceInPausedMenu(deltaTime: Float)
}

extension LocomotionBridgePort {
    public func writeReal(_ value: Float, to name: String) {
        write(.real(value), to: name)
    }
}
