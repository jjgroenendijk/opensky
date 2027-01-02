public import OpenSkyBehavior
public import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface

/// What the world adapters use of `ActorGraphCoordinator`.
public protocol ActorGraphPort: AnyObject {
    associatedtype ActorGraphLoan: ActorGraphLoanPort
    var footIk: Bool { get set }
    var isEnabled: Bool { get }
    func instance(of actor: ReferenceKey) -> BehaviorGraphInstance?
    func movementStateName(of actor: ReferenceKey) -> String?
    func pose(of actor: ReferenceKey) -> SkinnedPoseBuffer?
    /// The actor runs no graph yet, and nothing says that it cannot.
    func resumeAfterInstantStop(_ actor: ReferenceKey)
    func isStarting(_ actor: ReferenceKey) -> Bool
    @discardableResult func raise(_ event: String, on actor: ReferenceKey) -> Bool
    /// Whether a transition started on the event since `raise` sent it; nil until the
    /// actor's graph has updated since then.
    func handled(_ event: String, on actor: ReferenceKey) -> Bool?
    /// Whether an active node of the actor's graph has a transition on the event now.
    func wouldTake(_ event: String, on actor: ReferenceKey) -> Bool
    func readout(for actor: ReferenceKey) -> ActorGraphReadout?
    /// Ends the actor's graph and forgets its variables; the next tick starts a new one.
    func startAnew(_ actor: ReferenceKey)
    func setMotion(_ motion: ActorGraphMotion, for actor: ReferenceKey)
    /// Crouches or stands the actor up, moving or not.
    func setSneaking(_ sneaks: Bool, for actor: ReferenceKey)
    /// Changes the actor's stance for one step of its graph.
    func toggleSneakOnce(_ actor: ReferenceKey)
    func isSneaking(_ actor: ReferenceKey) -> Bool
    func isSprinting(_ actor: ReferenceKey) -> Bool
    @discardableResult func setVariable(
        _ value: BehaviorVariableValue,
        named name: String,
        on actor: ReferenceKey
    ) -> Bool
    func giveBack(_ actor: ReferenceKey)
    func lend(_ actor: ReferenceKey) -> ActorGraphLoan?
    func report(_ names: [String], from actor: ReferenceKey)

    func awaitEvent(_ event: String, on actor: ReferenceKey) -> UInt64?
    func tick(deltaTime: Float)
    /// Called once a save is restored, before its actors show.
    func saveLoaded()
    /// What a save keeps of every actor's graph.
    func savedGraphs() -> [ReferenceKey: SavedActorGraphs]
    /// Ends the running graphs; each actor's next one goes on from its part of `saved`.
    func restoreGraphs(_ saved: [ReferenceKey: SavedActorGraphs])
    func variable(named name: String, on actor: ReferenceKey) -> BehaviorVariableValue?
    func seconds(until mark: String, after event: String, on actor: ReferenceKey) -> Float?
    /// The root travel the actor's graph gave since the last call, whatever drives the
    /// actor; nil without a running graph. Travel is kept only while `collecting`.
    func takeRootTravel(of actor: ReferenceKey, collecting: Bool) -> GraphRootTravel?
    func variableResolution(player: BehaviorVariableStore?) -> GraphVariableResolution
}
