public import OpenSkyConditions
public import OpenSkyFormatsAnimation
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface

/// What the world adapters use of `IdleCoordinator`.
public protocol IdlePort: AnyObject {
    @discardableResult func fireIdle(
        _ idle: ResolvedFormID,
        on actor: ReferenceKey,
        target: ReferenceKey?,
        ignoringConditions: Bool
    ) -> IdleReport?
    /// Sends an action such as `ActionActivate` at `target` to the actor's animation. Nil when
    /// no idle of the action fits.
    @discardableResult func fireAction(
        _ action: String, on actor: ReferenceKey, target: ReferenceKey?
    ) -> IdleReport?
    /// True when a kill move holds `actor`'s death back; the attempt is noted.
    func holdsDeath(of actor: ReferenceKey) -> Bool
    /// `KillActor` or `KillMoveEnd` ends `actor`'s kill-move hold.
    func endKillMoveHold(of actor: ReferenceKey, on event: String) -> KillMoveHoldEnd
    /// `PlayIdle`: nil when the call returns true.
    func playScriptedIdle(
        _ idle: ResolvedFormID, on actor: ReferenceKey, target: ReferenceKey?,
        isKnockedDown: Bool
    ) -> ScriptedIdleRefusal?
    /// The graph event that the tree of `action` picks. `adjusting` changes the facts its
    /// conditions read.
    func actionEvent(
        _ action: String, for actor: ReferenceKey,
        adjusting: ((inout ConditionContext) -> Void)?
    ) -> String?
    func actionClips(
        _ action: String, for actor: ReferenceKey, target: ReferenceKey?,
        variables: [String: Float]
    ) -> [(event: String, travel: IdleClipTravel?)]
    /// The clips of the sequence that the tree of `action` picks; empty for no sequence.
    func sequenceClips(
        _ action: String, for actor: ReferenceKey, target: ReferenceKey?,
        variables: [String: Float]
    ) -> [IdleSequenceClip]
    func idlePasses(
        _ idle: ResolvedFormID, for actor: ReferenceKey, target: ReferenceKey?
    ) -> Bool
    func loadedActionClips(
        _ action: String, for actor: ReferenceKey, motion: ReferenceMotionFacts?
    ) -> [(event: String, travel: IdleClipTravel)]?
    func addDependent(_ dependent: ReferenceKey, of owner: ReferenceKey)
    func allowPreviousMarker(_ actor: ReferenceKey)
    @discardableResult func enterFurniture(_ actor: ReferenceKey, use: FurnitureUse) -> IdleReport?
    /// Chooses the first of `uses` whose entry idle passes, for the furniture `actor` walks to,
    /// and loads its clips. Its later entry plays that idle. An empty list ends the plan.
    @discardableResult func planFurniture(_ actor: ReferenceKey, uses: [FurnitureUse])
        -> FurnitureUse?
    /// Each of `uses` whose entry idle passes for `actor`, with the motion of its clip. Nil while
    /// a motion still loads.
    func furnitureEntries(
        _ actor: ReferenceKey, uses: [FurnitureUse]
    ) -> [(use: FurnitureUse, motion: AnimationRootMotion?)]?
    /// Plays the idle of a reaction to the player, if one passes its conditions.
    func react(to moment: ReactionMomentResolution)
    /// Asks for the idle of eating `food`, or one random entry of a form list. Nil is the
    /// game's default food.
    func eat(_ actor: ReferenceKey, food: ResolvedFormID?) -> SandboxMealIdle
    /// Ends the idle of a standing eater; a seat's exit replaces the idle of a seated one.
    func stopEating(_ actor: ReferenceKey)
    func enterFurnitureInstantly(_ actor: ReferenceKey, use: FurnitureUse) -> Bool
    var furnitureResolution: FurnitureConditionResolution { get }
    var seatedCollision: SeatedCollisionLedger { get }
    func holdsMarker(_ actor: ReferenceKey) -> Bool
    func keepsMarker(_ marker: ReferenceKey, actor: ReferenceKey) -> Bool
    func idleBone(of actor: ReferenceKey, named bone: String) -> SIMD3<Float>?
    func idleBoneForward(of actor: ReferenceKey, named bone: String) -> SIMD3<Float>?
    func idleStart(of actor: ReferenceKey) -> Float?
    func isExitLoading(_ actor: ReferenceKey) -> Bool
    func isEntryLoading(_ actor: ReferenceKey) -> Bool
    func lastReport(of actor: ReferenceKey) -> IdleReport?
    @discardableResult func leaveFurniture(_ actor: ReferenceKey, exit: FurnitureExit)
        -> IdleReport?
    /// The whole motion of the idle the actor's instant exit picked.
    func instantExitMotion(of actor: ReferenceKey) -> AnimationRootMotion?
    /// Ends the actor's furniture state at once, so `GetSitting` answers 0.
    func forgetFurniture(_ actor: ReferenceKey)
    /// The actor's idle and furniture end, a waiting idle too.
    func startAnew(_ actor: ReferenceKey)
    @discardableResult func respondToFurnitureEvent(
        _ name: String, from actor: ReferenceKey
    ) -> FurnitureResponse?
    /// The graph events whose action a mod's response files changed for `actor`.
    func eventChanges(for actor: ReferenceKey) -> [String: String?]
    /// The declared events an actor's own graph sent, which load, show, and remove its
    /// animation objects. A payload follows a dot.
    func hearObjectEvents(_ events: [String], from actor: ReferenceKey)
    func leaveMarker(_ actor: ReferenceKey)
    func pairedAnimation(of actor: ReferenceKey) -> PairedAnimationPlay?
    /// The furniture the actor's sit step heads for, before it sits; nil clears it.
    func recordFurniture(_ actor: ReferenceKey, use: FurnitureUse?)
    var lastKillMoveMiss: KillMoveMiss? { get }
    var pairs: [PairedAnimationPlay] { get }
    /// Starts a paired clip by its event, without an idle record. False when the lead's graph
    /// does not take the event.
    func startPair(_ event: String, lead: ReferenceKey, partner: ReferenceKey) -> Bool
    /// The free markers in `area` whose idles pass for `actor`.
    func sandboxMarkers(for actor: ReferenceKey, in area: IdleSearchArea) -> [SandboxOffer]
    func removeDependent(_ dependent: ReferenceKey, of owner: ReferenceKey)
    func rootMotion(of actor: ReferenceKey) -> (motion: AnimationRootMotion, elapsed: Float)?
    func playsSeatIdle(_ actor: ReferenceKey) -> Bool
    func startKillMove(
        _ action: String,
        attacker: ReferenceKey,
        target: ReferenceKey,
        kills: Bool
    ) -> Bool
    var store: IdleStore? { get }

    func idleSnapshot(for actor: ReferenceKey?) -> IdleControlSnapshot
    func savedIdlePlays() -> [ReferenceKey: SavedIdlePlay]
    func restoreIdlePlays(_ saved: [ReferenceKey: SavedIdlePlay])

    func advance()
}

/// The default arguments a protocol requirement cannot carry.
extension IdlePort {
    public func actionEvent(_ action: String, for actor: ReferenceKey) -> String? {
        actionEvent(action, for: actor, adjusting: nil)
    }

    @discardableResult public func fireIdle(
        _ idle: ResolvedFormID,
        on actor: ReferenceKey,
        ignoringConditions: Bool
    ) -> IdleReport? {
        fireIdle(idle, on: actor, target: nil, ignoringConditions: ignoringConditions)
    }

    @discardableResult public func leaveFurniture(_ actor: ReferenceKey) -> IdleReport? {
        leaveFurniture(actor, exit: .normal)
    }
}
