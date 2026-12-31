public import OpenSkyBehavior
public import OpenSkyWorldInterface

/// What the world adapters use of `LocomotionBridge`.
public protocol LocomotionBridgePort: AnyObject {
    associatedtype ActorStateGraphInputs: ActorStateGraphInputsPort
    associatedtype LocomotionStatus: LocomotionStatusPort
    var actorState: ActorStateGraphInputs { get set }
    var footIk: Bool { get set }
    var graph: BehaviorGraphInstance? { get }
    /// The graph that poses the first-person arms; nil until it is attached.
    var firstPersonGraph: BehaviorGraphInstance? { get }
    var isRunAllowed: Bool { get set }
    /// A held item heavier than the grab limit; it stops running like over-encumbrance.
    var isCarryingHeavyItem: Bool { get set }
    var isSprintAllowed: Bool { get set }
    /// The player's `WaterWalking` is not 0: it stands on water and never swims.
    var walksOnWater: Bool { get }
    /// A look target that replaces the view's, such as the race menu's head look.
    var lookTargetOverride: SIMD3<Float>? { get set }
    /// The walk and run speed of the player's present movement type, in units a second.
    var walkRunSpeeds: (walk: Float, run: Float) { get }
    @discardableResult func drainMountEvents() -> [String]
    var pose: SkinnedPoseBuffer { get }
    func raise(_ name: String)
    @discardableResult func raiseGraphEvent(named name: String) -> Bool
    func restartGraphs()
    var status: LocomotionStatus { get }
    /// Loads the clips of an idle for both graphs. True when both have them.
    func prepareIdle(_ event: String, isInstantEntry: Bool) -> Bool
    func idleStopped(isInstant: Bool)
    func write(_ value: BehaviorVariableValue, to name: String)
    /// A real variable of the third-person graph; nil when it has none.
    func realVariable(named name: String) -> Float?
}

extension LocomotionBridgePort {
    public func writeReal(_ value: Float, to name: String) {
        write(.real(value), to: name)
    }
}
