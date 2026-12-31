// The package engine's world, forwarded to its adapters.

import OpenSkyActorPresentation
public import OpenSkyAIPackages
public import OpenSkyCombatInterface
public import OpenSkyConditions
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyScriptingInterface
import OpenSkySessionInterface
public import OpenSkyWorldInterface
public import OpenSkyWorldState

extension AIWorlds {
    public var packageDrivesPlayer: Bool {
        packageMoves.packageDrivesPlayer
    }

    public func packagePlace(
        of location: Package.Location, actor: ReferenceKey, aliasQuest: FormID?
    ) -> PackagePlace? {
        AIPackageSteps(owner: self).packagePlace(
            of: location,
            actor: actor,
            aliasQuest: aliasQuest
        )
    }

    public func packageActorHoldsIdleMarker(_ actor: ReferenceKey) -> Bool {
        packageMoves.packageActorHoldsIdleMarker(actor)
    }

    public func packageActorFlies(_ actor: ReferenceKey) -> Bool {
        packageMoves.packageActorFlies(actor)
    }

    public func packageActorFlightPhase(_ actor: ReferenceKey) -> DragonFlightPhase {
        packageMoves.packageActorFlightPhase(actor)
    }

    public func packageIsSkyMarker(_ reference: ReferenceKey) -> Bool {
        packageMoves.packageIsSkyMarker(reference)
    }

    public func packageSandboxActivityEnded(_ activity: SandboxActivity, actor: ReferenceKey) {
        packageMoves.packageSandboxActivityEnded(activity, actor: actor)
    }

    public func packageActorIsSeated(_ actor: ReferenceKey) -> Bool {
        packageMoves.packageActorIsSeated(actor)
    }

    public func packageActorEats(
        _ actor: ReferenceKey, _ meal: PackageMeal
    ) -> SandboxMealIdle {
        packageFood.eat(actor, meal)
    }

    public func packageActorTakesFood(
        _ actor: ReferenceKey, _ food: Package.Target
    ) -> PackageFoodTake {
        packageFood.takeFood(food, for: actor)
    }

    public func movePackageActor(_ move: PackageMove) -> PackageMoveResult {
        packageMoves.movePackageActor(move)
    }

    public func packageAliasStacks() -> [ReferenceKey: [PackageAliasStack]] {
        packageMoves.packageAliasStacks()
    }

    public func packagePatrolPath(
        from start: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> [SIMD3<Float>]? {
        packageMoves.packagePatrolPath(from: start, actor: actor, aliasQuest: aliasQuest)
    }

    public func packageSkyMarkers(
        from start: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> [SkyMarker] {
        packageMoves.packageSkyMarkers(from: start, actor: actor, aliasQuest: aliasQuest)
    }

    public func packagePatrolMarkers(
        from start: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> [PatrolMarker] {
        packageMoves.places.packagePatrolMarkers(from: start, actor: actor, aliasQuest: aliasQuest)
    }

    public func packageHasEndHeading(_ reference: ReferenceKey) -> Bool {
        packageMoves.places.hasEndHeading(reference)
    }

    public func packageProcedure(_ event: PackageScriptEvent) {
        AIPackageSteps(owner: self).packageProcedure(event)
    }

    public func packageLeveledRoll(of actor: ReferenceKey, base: FormID) -> LeveledRoll? {
        packageState.packageLeveledRoll(of: actor, base: base)
    }

    public func packageResidents() -> [RuntimeReferenceEntry]? {
        packageState.packageResidents()
    }

    public var packageClock: GameClock? {
        packageState.packageClock
    }

    public func packageConditionContext(clock: GameClock) -> ConditionContext {
        packageState.packageConditionContext(clock: clock)
    }

    public func packageActorPosition(_ actor: ReferenceKey) -> SIMD3<Float>? {
        packageMoves.packageActorPosition(actor)
    }

    public func packageReferenceKind(
        _ reference: ReferenceKey
    ) -> PackagePlaceReference.Kind {
        packageMoves.packageReferenceKind(reference)
    }

    private var activation: AIPackageActivateAdapter {
        AIPackageActivateAdapter(seating: seating, packageState: packageState)
    }

    public func packageFind(of reference: ReferenceKey, actor: ReferenceKey) -> PackageFind {
        packageActs.finder.find(of: reference, for: actor)
    }

    public func packageExtraReach(of reference: ReferenceKey) -> Float {
        activation.extraReach(of: reference)
    }

    public func packageActorPlaysActivate(_ actor: ReferenceKey, at target: ReferenceKey) {
        activation.playAction(actor, at: target)
    }

    public func packageNextPlace(after reference: ReferenceKey) -> PackagePlaceStep? {
        packageMoves.packageNextPlace(after: reference)
    }

    public func packageGuardCandidates() -> [GuardCandidate] {
        guards.candidates()
    }

    public func packageGuardSuspects(
        of actor: ReferenceKey, matching query: GuardSuspectQuery,
        among candidates: [GuardCandidate]
    ) -> [GuardSuspect] {
        guards.suspects(of: actor, matching: query, among: candidates)
    }

    public func packageActorTurnsToWarn(
        _ actor: ReferenceKey, intruder: ReferenceKey
    ) -> Bool {
        guards.turnsToWarn(intruder, by: actor)
    }

    public func packageActorIsDown(_ actor: ReferenceKey) -> Bool {
        guards.isDown(actor)
    }

    public func packageSight(
        of actor: ReferenceKey, toward target: ReferenceKey
    ) -> PackageSight {
        guards.sight(of: actor, toward: target)
    }

    public func packageActorRadius(_ actor: ReferenceKey) -> Float {
        guards.radius(of: actor)
    }

    public func packageActorAwareness(
        of actor: ReferenceKey, toward target: ReferenceKey
    ) -> AggroAwareness {
        packageState.packageActorAwareness(of: actor, toward: target)
    }

    public func packageActorEnergy(_ actor: ReferenceKey) -> Float? {
        seating.actorEnergy(actor)
    }

    public func packageActorSpace(_ actor: ReferenceKey) -> SceneSpace? {
        packageMoves.packageActorSpace(actor)
    }

    public func packageActorGait(_ actor: ReferenceKey) -> LocomotionGait? {
        packageState.packageActorGait(actor)
    }

    public func isWithin(_ location: Package.Location, actor: ReferenceKey) -> Bool {
        packageState.isWithin(location, actor: actor)
    }

    public func packageActorActivity(_ actor: ReferenceKey) -> PackageActorActivity {
        packageState.packageActorActivity(actor)
    }

    public func packageActorLies(_ actor: ReferenceKey) -> Bool {
        seating.actorLies(actor)
    }

    public func isAIDisabled(_ actor: ReferenceKey) -> Bool {
        packageState.isAIDisabled(actor)
    }

    public func packageReference(
        _ target: Package.Target, actor: ReferenceKey, aliasQuest: FormID?
    ) -> ReferenceKey? {
        packageActs.packageReference(target, actor: actor, aliasQuest: aliasQuest)
    }

    public func stopPackageActor(_ actor: ReferenceKey) {
        packageActs.stopPackageActor(actor)
    }

    public func setPackageActorSneaking(_ actor: ReferenceKey, sneaks: Bool) {
        packageActs.setPackageActorSneaking(actor, sneaks: sneaks)
    }

    public func packageAction(
        _ action: PackageAction,
        actor: ReferenceKey
    ) -> PackageActionResult {
        if case let .activate(target) = action, activation.mustWait(for: target, by: actor) {
            return .retry(afterSeconds: 0)
        }
        return packageActs.packageAction(action, actor: actor)
    }

    public func activate(
        _ target: ReferenceKey,
        by actor: ReferenceKey
    ) -> PackageActionResult {
        packageActs.activate(target, by: actor)
    }

    public func packageSituations(of actors: [ReferenceKey])
        -> [ReferenceKey: PackageSituation]
    {
        situations.packageSituations(of: actors)
    }

    public func packageOwnedCell(of actor: ReferenceKey) -> CellSceneLocation? {
        packageActs.doorLocks.ownedCell(of: actor)
    }

    public func isPackageCellLoaded(_ cell: CellSceneLocation) -> Bool {
        packageActs.doorLocks.isLoaded(cell)
    }
}

/// Moves package actors and runs package procedures.
struct AIPackageSteps {
    let owner: AIWorlds

    func moveActor(
        _ actor: ReferenceKey,
        to point: SIMD3<Float>
    ) -> NPCMoveCommandResult {
        let navigation = owner.navigation
        return navigation.moveActor(actor, to: point)
    }

    func packagePlace(
        of location: Package.Location, actor: ReferenceKey, aliasQuest: FormID?
    ) -> PackagePlace? {
        let packageMoves = owner.packageMoves
        return packageMoves.packagePlace(of: location, actor: actor, aliasQuest: aliasQuest)
    }

    func packageProcedure(_ event: PackageScriptEvent) {
        let packageActs = owner.packageActs
        let packageMoves = owner.packageMoves
        if event.unlocksDoors {
            _ = packageActs.doorLocks.unlockOwnedDoors(of: event.actor)
        }
        if let idle = packageActs.runRecordEvent(event) {
            packageMoves.playEventIdle(idle, on: event.actor)
        }
        packageMoves.packageProcedure(event)
    }
}
