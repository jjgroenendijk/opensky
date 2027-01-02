public import OpenSkyCombatInterface
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
public import OpenSkyWorldState

/// What the world adapters use of `PackageCoordinator`.
public protocol PackagePort: AnyObject {
    associatedtype PackageOverrideExecution: PackageOverrideExecutionPort
    associatedtype ActorPackageRuntime: ActorPackageRuntimePort
    func advance(by delta: Float)
    func advanceBumps(_ contacts: [BumpContact], now: Double) -> [BumpCommand]
    func clearOverride(owner: PackageOverrideOwner, actor: ReferenceKey)
    func evaluate(_ actor: ReferenceKey)
    /// At the next update the loaded actor picks its package anew and starts at its place.
    func startAnew(_ actor: ReferenceKey)
    /// What the package `actor` runs says about its look and its body.
    func packageLook(of actor: ReferenceKey) -> PackageLook
    func flightArrived(_ actor: ReferenceKey)
    func flightTarget(of actor: ReferenceKey) -> PackageFlightTarget?
    /// The package of a flying actor asks for run speed.
    func fliesAtRun(_ actor: ReferenceKey) -> Bool
    /// Whether the actor runs a follow procedure whose target is the player.
    func followsPlayer(_ actor: ReferenceKey) -> Bool
    /// The actors whose follow procedure has `leader` as its target.
    func followers(of leader: ReferenceKey) -> [ReferenceKey]
    func followRunSlowdown(for actor: ReferenceKey) -> FollowSettings?
    /// Whether an NPC's getting on or off a mount holds the death of `key`.
    func holdsDeath(of key: ReferenceKey) -> Bool
    func holdCommanded(_ actor: ReferenceKey)
    func ignoresCombat(_ actor: ReferenceKey) -> Bool
    /// The actors whose package holds the weapon drawn now.
    func weaponDrawnActors() -> Set<ReferenceKey>
    /// Whether the running package keeps the actor from picking a weapon as it dresses.
    func leavesWeaponsOut(_ actor: ReferenceKey) -> Bool
    /// The area a HoldPosition package gives the actor for a fight.
    func combatHoldPlace(of actor: ReferenceKey) -> CombatHoldPlace?
    func movementSettled(actor: ReferenceKey, reason: NPCMovementSettleReason)
    func packageLocation(of actor: ReferenceKey) -> SIMD3<Float>?
    /// Where the actor stood when its current package was picked.
    func packageStart(of actor: ReferenceKey) -> PackageStart?
    func ambushArea(of actor: ReferenceKey) -> PackageAmbushArea?
    /// A new game: every persistent actor goes to the place of its package for the hour.
    func placeActorsAtPackagePlaces()
    /// A rest starts, passes one step of game time, and ends.
    func beginRest()
    func passRestStep(gameSeconds: Double)
    func endRest()
    /// A fast travel of so many real seconds.
    func passTravel(seconds: Float)
    func readout(for actor: ReferenceKey) -> PackageActorReadout?
    func readouts() -> [PackageActorReadout]
    /// The last off-screen update of an actor no loaded cell holds, as one line.
    func offscreenReadout(for actor: ReferenceKey) -> String?
    /// The AI process levels in numbers: the actors on each level, the Low pass, the budget.
    var processReadout: [String: Double] { get }
    func recordMove(_ result: NPCMoveCommandResult, for actor: ReferenceKey)
    func releaseCommanded(_ actor: ReferenceKey)
    /// A loaded save or a new game replaced the world.
    func sessionReplaced()
    /// Where each loaded actor is in its package, for a save.
    func savedRuns() -> [ReferenceKey: SavedPackageRun]
    /// Gives each actor of a loaded save its place in its package, after `sessionReplaced()`.
    func resumeRuns(_ runs: [ReferenceKey: SavedPackageRun])
    /// The mount of each rider in the saddle, for a save.
    func savedRides() -> [ReferenceKey: ReferenceKey]
    /// Gives each rider of a loaded save its mount, after `sessionReplaced()`.
    func resumeRides(_ rides: [ReferenceKey: ReferenceKey])
    func resume(_ actor: ReferenceKey)
    func runOverride(_ override: PackageOverride, actor: ReferenceKey) -> PackageOverrideProgress
    /// Another override took the place of the one `owner` gave the actor.
    func isOverrideReplaced(owner: PackageOverrideOwner, actor: ReferenceKey) -> Bool
    var runtime: ActorPackageRuntime? { get }
    func suspend(_ actor: ReferenceKey)
    /// The actor flees from `threat` outside combat. False when it cannot.
    /// Every actor that flees from `threat` stops.
    func endFlights(from threat: ReferenceKey)
    @discardableResult func startFlight(of actor: ReferenceKey, from threat: ReferenceKey) -> Bool
    /// Whether the actor flees outside combat.
    func isFleeing(_ actor: ReferenceKey) -> Bool
    /// The actor stands after a conversation, until the seconds end or a script evaluates it.
    func stand(_ actor: ReferenceKey)
    func endStanding(_ actor: ReferenceKey)
    func isSuspended(_ actor: ReferenceKey) -> Bool
    /// Whether a package that the engine made goes over the chosen one: the stay with the
    /// player, a bump reaction, or a guard's warning.
    func runsEnginePackage(_ actor: ReferenceKey) -> Bool
    func template(of package: FormID) -> FormID?
    var trespassWarnings: [ReferenceKey: Int] { get }
    /// The NPCs each guard may take for an intruder in the place it keeps.
    var guardSuspects: [ReferenceKey: [ReferenceKey]] { get }
    func sandboxArea(of actor: ReferenceKey) -> IdleSearchArea?
    func sandboxPlace(of actor: ReferenceKey) -> PackagePlace?
    func allowsSandboxConversation(_ actor: ReferenceKey) -> Bool

    var executions: [ReferenceKey: PackageOverrideExecution] { get }
    var lastMoves: [ReferenceKey: NPCMoveCommandResult] { get }
}

/// The default arguments a protocol requirement cannot carry.
extension PackagePort {}
