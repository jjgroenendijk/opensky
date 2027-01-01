// A package session for the coordinator tests: it records walks, stops, acts and
// fragments, and answers every question with a setting the test controls.

@testable import OpenSkyAIPackages
import OpenSkyCombatInterface
@testable import OpenSkyConditions
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import simd

@MainActor
final class FakePackageWorld: PackageWorld {
    var residents: [RuntimeReferenceEntry]? = []
    /// What a flight outside combat reads.
    var flightDoors: [FlightDoor] = []
    var flightThreats: [ReferenceKey: FlightThreatSense] = [:]
    var actorsHostileToPlayer: Set<ReferenceKey> = []
    var packageClock: GameClock? = GameClock(hour: 9)
    private(set) var contextReads = 0
    var conditionContext = ConditionContext()
    private(set) var moves: [SIMD3<Float>] = []
    private(set) var gaits: [LocomotionGait?] = []
    private(set) var walkRunBlends: [Float?] = []
    private(set) var movers: [ReferenceKey] = []
    var horse: ReferenceKey?
    private(set) var dismounts: [ReferenceKey] = []
    /// The actors that walked into a cell that is not built with them yet.
    var awaitingRebuild: Set<ReferenceKey> = []
    var refusesMoves = false
    var drivesPlayer = false
    var activity: PackageActorActivity = .free
    /// The actors that do something else than `activity`.
    var activities: [ReferenceKey: PackageActorActivity] = [:]
    /// What an object list knows of each reference. The others are free things.
    var finds: [ReferenceKey: PackageFind] = [:]
    var aliasStacks: [ReferenceKey: [PackageAliasStack]] = [:]
    var offscreenArrivals: [ReferenceKey: OffscreenActor] = [:]
    var holdsIdleMarker = false
    var flies = false
    var flightPhase = DragonFlightPhase.grounded
    var lostGrabTargets: Set<ReferenceKey> = []
    var skyMarkerReferences: Set<ReferenceKey> = []
    /// The turn still left that `turnPackageActor` answers. Nil: the actor cannot turn.
    var turnLeft: Float?
    var ownedCell: CellSceneLocation?
    var ownedCellIsLoaded = true
    var feet = SIMD3<Float>.zero
    private(set) var seatings: [PackageSeat] = []
    private(set) var instantSeatings = 0
    var lateInstantSeatings = 0
    private(set) var stops: [ReferenceKey] = []
    private(set) var scriptEvents: [PackageScriptEvent.Kind] = []
    private(set) var actions: [PackageAction] = []
    static let place = SIMD3<Float>(100, 0, 0)
    var placeRadius: Int32 = 0
    static let patrol = [SIMD3<Float>(10, 0, 0), SIMD3<Float>(20, 0, 0)]
    /// The markers of every patrol, from its start marker on.
    var patrolPath = patrol
    var isWorldCovered = false
    var offscreenActorList: [OffscreenActor] = []
    var offscreenLoaded = false
    /// The answers about an unloaded actor's targets, patrol, path, and speed. Nil: a path is
    /// one straight line to its goal, or a load door there from another space.
    var offscreenTargets: [ReferenceKey: OffscreenTarget] = [:]
    var offscreenStops: [OffscreenPatrolStop] = []
    var offscreenPathPoints: [OffscreenPathPoint]?
    /// False when the navmesh no longer joins the points of a saved path.
    var pathConnects = true
    var hasOffscreenRoute = true
    var hasNavmesh = true
    var offscreenPlaces: [UInt32: OffscreenPlace] = [:]
    private(set) var offscreenPathGoals: [OffscreenPlace] = []
    private(set) var offscreenLines: [FormID] = []
    var offscreenMiddleLow: Set<ReferenceKey> = []
    /// What the stopwatch of a pass reads, in milliseconds.
    var offscreenSpent: Double = 0
    private(set) var respawnPasses: [Double] = []
    private(set) var skippedWalks: [Float] = []
    private(set) var navmeshPlacements: [(actor: ReferenceKey, spread: NavigationSpread?)] = []
    /// Whether an actor finds a point when it comes into the loaded area.
    var arrivesOnNavmesh = false
    private(set) var restStops = 0
    /// Where a walker was when its cell unloaded.
    var walkedTo: [ReferenceKey: SIMD3<Float>] = [:]
    private(set) var stoodArrivals: [ReferenceKey] = []
    private(set) var offscreenMoves: [(actor: ReferenceKey, place: OffscreenPlace)] = []
    static let stall = OffscreenPlace(
        location: .exterior(CellCoordinate(x: 40, y: -24)), worldspace: "RiftenWorld",
        point: place
    )

    /// The reference the package place is near, and where each reference stands.
    var placeReference: PackagePlaceReference?
    var positions: [ReferenceKey: SIMD3<Float>] = [:]
    /// References that are not in memory.
    var missing: Set<ReferenceKey> = []
    /// The place of every "near linked reference" location.
    var linkedPlace: PackagePlace?
    var nextPlaces: [ReferenceKey: PackagePlaceStep] = [:]

    /// What every actor knows of each target.
    var sights: [ReferenceKey: PackageSight] = [:]
    var radius: Float = 20

    /// What each reference is, the space each actor stands in, and what a guard knows.
    var referenceKinds: [ReferenceKey: PackagePlaceReference.Kind] = [:]
    var spaces: [ReferenceKey: SceneSpace] = [:]
    var awareness = AggroAwareness.detected

    func packageReferenceKind(_ reference: ReferenceKey) -> PackagePlaceReference.Kind {
        referenceKinds[reference] ?? .other
    }

    /// What each reference adds to the reach of an Activate, and the activate actions played.
    var extraReaches: [ReferenceKey: Float] = [:]
    private(set) var activateActions: [ReferenceKey] = []

    func packageExtraReach(of reference: ReferenceKey) -> Float {
        extraReaches[reference] ?? 0
    }

    func packageActorPlaysActivate(_: ReferenceKey, at target: ReferenceKey) {
        activateActions.append(target)
    }

    func packageActorSpace(_ actor: ReferenceKey) -> SceneSpace? {
        spaces[actor]
    }

    /// Whom a guard may warn. Each stands where `positions` says.
    var suspects: [ReferenceKey] = []
    var downActors: Set<ReferenceKey> = []
    private(set) var suspectQueries: [GuardSuspectQuery] = []

    private(set) var candidateReads = 0

    func packageActorIsDown(_ actor: ReferenceKey) -> Bool {
        downActors.contains(actor)
    }

    func packageActorAwareness(
        of _: ReferenceKey, toward _: ReferenceKey
    ) -> AggroAwareness {
        awareness
    }

    func packageNextPlace(after reference: ReferenceKey) -> PackagePlaceStep? {
        nextPlaces[reference]
    }

    func seatPackageActor(_: ReferenceKey, in seat: PackageSeat, instantly: Bool) {
        seatings.append(seat)
        instantSeatings += instantly ? 1 : 0
    }

    private(set) var turnedTo: [Float] = []

    func turnPackageActor(_: ReferenceKey, toHeading heading: Float, within _: Float) -> Float? {
        turnedTo.append(heading)
        return turnLeft
    }

    /// The entry of each new walk to furniture.
    var seatEntry = FurnitureEntryChoice.noIdle
    private(set) var goalRadii: [PackageGoalRadius?] = []

    func packageSeatEntry(_: ReferenceKey, into _: PackageSeat) -> FurnitureEntryChoice {
        seatEntry
    }

    var sandboxOffers: [SandboxOffer] = []
    var sandboxSeat: PackageSeat?
    private(set) var sandboxRequests: [(actor: ReferenceKey, request: SandboxSeatRequest)] = []
    private(set) var reservedSeats: [(furniture: ReferenceKey, index: Int)] = []

    func packageSandboxOffers(
        for actor: ReferenceKey, in request: SandboxSeatRequest
    ) -> [SandboxOffer] {
        sandboxRequests.append((actor, request))
        return sandboxOffers
    }

    func packageSandboxSeat(
        for _: ReferenceKey, in furniture: ReferenceKey, index: Int
    ) -> PackageSeat? {
        reservedSeats.append((furniture, index))
        return sandboxSeat
    }

    func packagePlace(
        of location: Package.Location, actor _: ReferenceKey, aliasQuest _: FormID?
    ) -> PackagePlace? {
        guard location.kind != .nearLinkedReference else { return linkedPlace }
        return location.formID == FormID(0x700)
            ? PackagePlace(point: Self.place, radius: placeRadius, reference: placeReference) : nil
    }

    func movePackageActor(_ move: PackageMove) -> PackageMoveResult {
        gaits.append(move.gait)
        facingRequests.append(move.asksFacing)
        limits.append(move.limits)
        goalRadii.append(move.goalRadius)
        walkRunBlends.append(move.walkRunBlend)
        moves.append(move.point)
        movers.append(move.actor)
        return refusesMoves ? .busy : .started
    }

    func packagePatrolPath(
        from _: Package.Target, actor _: ReferenceKey, aliasQuest _: FormID?
    ) -> [SIMD3<Float>]? {
        patrolPath
    }

    var skyMarkers: [SkyMarker] = []
    /// Whether each walk asked for a facing.
    private(set) var facingRequests: [Bool] = []
    private(set) var limits: [WalkLimits] = []

    func packageSkyMarkers(
        from _: Package.Target, actor _: ReferenceKey, aliasQuest _: FormID?
    ) -> [SkyMarker] {
        skyMarkers
    }

    func packageAction(_ action: PackageAction, actor _: ReferenceKey) -> PackageActionResult {
        actions.append(action)
        return .done
    }

    /// The state of the one ride. With `playsDismount` a test ends the dismount itself.
    var ride = PackageRide.over
    var playsDismount = false

    /// Where a rider walks to; nil puts it in the saddle at once.
    var mountPlace: PackageMountPlace?
    private(set) var boarders: [ReferenceKey] = []
    private(set) var savedSeats: [ReferenceKey] = []
    /// The actors that lie knocked down.
    var fallen: Set<ReferenceKey> = []

    func packageActorLies(_ actor: ReferenceKey) -> Bool {
        fallen.contains(actor)
    }

    func dismountPackageActor(_ rider: ReferenceKey, atOnce: Bool) {
        dismounts.append(rider)
        ride = playsDismount && !atOnce ? .gettingOff : .over
    }

    func packageRide(of _: ReferenceKey) -> PackageRide {
        ride
    }

    func packageActorAwaitsRebuild(_ actor: ReferenceKey) -> Bool {
        awaitingRebuild.contains(actor)
    }

    func packageProcedure(_ event: PackageScriptEvent) {
        scriptEvents.append(event.kind)
    }

    func packageActorActivity(_ actor: ReferenceKey) -> PackageActorActivity {
        activities[actor] ?? activity
    }

    func packageFind(of reference: ReferenceKey, actor _: ReferenceKey) -> PackageFind {
        finds[reference] ?? PackageFind(reference: reference)
    }

    func packageActorHoldsIdleMarker(_: ReferenceKey) -> Bool {
        holdsIdleMarker
    }

    func stopPackageActor(_ actor: ReferenceKey) {
        stops.append(actor)
    }

    /// The seat `packageSeat` offers, the seat the actor sits in, and each unseat asked for.
    var offeredSeat: PackageSeat?
    var occupiedSeat: PackageSeat?
    var mealIdle = SandboxMealIdle.plays
    private(set) var meals: [ReferenceKey] = []

    func packageActorEats(_ actor: ReferenceKey, _ meal: PackageMeal) -> SandboxMealIdle {
        meals.append(actor)
        eaten.append(meal)
        return mealIdle
    }

    var foodTake = PackageFoodTake.noFood
    private(set) var eaten: [PackageMeal] = []

    func packageActorTakesFood(_: ReferenceKey, _: Package.Target) -> PackageFoodTake {
        foodTake
    }

    private(set) var endedActivities: [SandboxActivity] = []

    func packageSandboxActivityEnded(_ activity: SandboxActivity, actor _: ReferenceKey) {
        endedActivities.append(activity)
    }

    private(set) var sneakChanges: [Bool] = []
    private(set) var unseats: [PackageSeat?] = []
    /// What every target input resolves to.
    var targetReference: ReferenceKey?

    func packageReference(
        _: Package.Target, actor _: ReferenceKey, aliasQuest _: FormID?
    ) -> ReferenceKey? {
        targetReference
    }

    func packageSeat(
        in furniture: ReferenceKey, actor _: ReferenceKey, animation _: UInt16
    ) -> PackageSeat? {
        offeredSeat?.furniture == furniture ? offeredSeat : nil
    }

    /// What became of the place a sandboxing actor got up from.
    var placeHold = SandboxPlaceHold.held

    func unseatPackageActor(_: ReferenceKey, from seat: PackageSeat?) {
        unseats.append(seat)
        if seat != nil {
            occupiedSeat = nil
        }
    }

    func packageResidents() -> [RuntimeReferenceEntry]? {
        residents
    }

    var packageDrivesPlayer: Bool {
        drivesPlayer
    }
}

extension FakePackageWorld {
    func packageActorPosition(_ key: ReferenceKey) -> SIMD3<Float>? {
        guard !missing.contains(key) else { return nil }
        return positions[key] ?? feet
    }
}

extension FakePackageWorld {
    func packagePlaceLeft(_: SandboxHeldPlace, by _: ReferenceKey) -> SandboxPlaceHold {
        placeHold
    }

    func packageActorSeat(_: ReferenceKey) -> PackageSeat? {
        occupiedSeat
    }

    func packageActorIsSeated(_: ReferenceKey) -> Bool {
        occupiedSeat != nil
    }

    func setPackageActorSneaking(_: ReferenceKey, sneaks: Bool) {
        sneakChanges.append(sneaks)
    }

    func packageConditionContext(clock _: GameClock) -> ConditionContext {
        contextReads += 1
        return conditionContext
    }
}

extension FakePackageWorld {
    func packageOwnedCell(of _: ReferenceKey) -> CellSceneLocation? {
        ownedCell
    }

    func isPackageCellLoaded(_: CellSceneLocation) -> Bool {
        ownedCellIsLoaded
    }

    func packageAliasStacks() -> [ReferenceKey: [PackageAliasStack]] {
        aliasStacks
    }
}

extension FakePackageWorld: OffscreenScheduleWorld {
    func skipLoadedWalks(seconds: Float) {
        skippedWalks.append(seconds)
    }

    func placeOnNavmesh(
        _ actor: ReferenceKey, spread: NavigationSpread?, heading _: Float?
    ) -> Bool {
        navmeshPlacements.append((actor, spread))
        return arrivesOnNavmesh
    }

    func stopPlayerRest() {
        restStops += 1
    }

    func respawnOffscreenActors(gameSeconds: Double) {
        respawnPasses.append(gameSeconds)
    }

    func offscreenActors() -> [OffscreenActor] {
        offscreenActorList
    }

    func offscreenArrival(_ actor: ReferenceKey) -> OffscreenActor? {
        offscreenArrivals[actor]
    }

    func offscreenPlace(of location: Package.Location, actor _: OffscreenActor) -> OffscreenPlace? {
        if let place = offscreenPlaces[location.value] {
            return place
        }
        return location.formID == FormID(0x700) ? Self.stall : nil
    }

    func offscreenTarget(_ reference: ReferenceKey) -> OffscreenTarget? {
        offscreenTargets[reference]
    }

    func offscreenPatrol(
        from _: Package.Target, actor _: OffscreenActor
    ) -> [OffscreenPatrolStop] {
        offscreenStops
    }

    func offscreenPath(
        of actor: OffscreenActor, to goal: OffscreenPlace
    ) -> [OffscreenPathPoint]? {
        offscreenPathGoals.append(goal)
        guard hasOffscreenRoute else { return nil }
        let isArrival = actor.place.space != goal.space
        return offscreenPathPoints ?? [OffscreenPathPoint(place: goal, isArrival: isArrival)]
    }

    func offscreenPathConnects(_: [OffscreenPathPoint], of _: OffscreenActor) -> Bool {
        pathConnects
    }

    func hasOffscreenNavmesh(at _: OffscreenPlace) -> Bool {
        hasNavmesh
    }

    /// 100 units a second, or 300 at a run.
    func offscreenSpeed(of _: OffscreenActor, runs: Bool) -> Float {
        runs ? 300 : 100
    }

    /// The speeds of a dragon, while `flies` is set.
    func offscreenFlightSpeed(of _: OffscreenActor, runs: Bool) -> Float? {
        guard flies else { return nil }
        return runs ? 7400 : 2000
    }

    func sayOffscreen(_ topic: FormID, speaker _: ReferenceKey) {
        offscreenLines.append(topic)
    }

    func isLoaded(_: OffscreenPlace) -> Bool {
        offscreenLoaded
    }

    func placeOffscreenActor(_ actor: ReferenceKey, at place: OffscreenPlace) {
        offscreenMoves.append((actor, place))
        offscreenActorList = offscreenActorList.map { listed in
            var moved = listed
            if listed.key == actor {
                moved.place = place
            }
            return moved
        }
    }

    func haltDeparted(_ actor: ReferenceKey) -> SIMD3<Float>? {
        walkedTo[actor]
    }

    func standArrived(_ actor: ReferenceKey) {
        stoodArrivals.append(actor)
    }

    func offscreenLevel(of actor: OffscreenActor) -> AIProcessLevel {
        offscreenMiddleLow.contains(actor.key) ? .middleLow : .low
    }

    func offscreenStopwatch() -> () -> Double {
        { self.offscreenSpent }
    }
}

extension FakePackageWorld {
    func packageGuardCandidates() -> [GuardCandidate] {
        candidateReads += 1
        return suspects.map { GuardCandidate(key: $0, point: positions[$0] ?? feet) }
    }

    func packageGuardSuspects(
        of _: ReferenceKey, matching query: GuardSuspectQuery, among _: [GuardCandidate]
    ) -> [GuardSuspect] {
        suspectQueries.append(query)
        return suspects.map {
            GuardSuspect(key: $0, point: positions[$0] ?? feet, isKnown: awareness != .unaware)
        }
    }

    func packageActorFlies(_: ReferenceKey) -> Bool {
        flies
    }

    func packageActorFlightPhase(_: ReferenceKey) -> DragonFlightPhase {
        flightPhase
    }

    func packageGrabTargetIsLost(_ target: ReferenceKey) -> Bool {
        lostGrabTargets.contains(target)
    }

    func packageIsSkyMarker(_ reference: ReferenceKey) -> Bool {
        skyMarkerReferences.contains(reference)
    }
}

extension FakePackageWorld {
    func packageMountPlace(
        for rider: ReferenceKey, claimed: Set<ReferenceKey>
    ) -> PackageMountPlace? {
        mountPlace.flatMap { claimed.union([rider]).contains($0.mount) ? nil : $0 }
    }

    func boardPackageActor(_ rider: ReferenceKey, at _: PackageMountPlace) {
        boarders.append(rider)
        ride = .gettingReady
    }

    func seatPackageActor(_ rider: ReferenceKey, onSaved mount: ReferenceKey) -> Bool {
        guard mount == horse else { return false }
        savedSeats.append(rider)
        ride = .riding
        return true
    }

    func mountPackageActor(_ rider: ReferenceKey, claimed: Set<ReferenceKey>) -> ReferenceKey? {
        let free = horse.flatMap { claimed.union([rider]).contains($0) ? nil : $0 }
        ride = free == nil ? .over : .riding
        return free
    }
}

extension FakePackageWorld {
    func packageFlightDoors(for _: ReferenceKey) -> [FlightDoor] {
        flightDoors
    }

    func packageFlightThreat(
        _ threat: ReferenceKey, of _: ReferenceKey
    ) -> FlightThreatSense? {
        flightThreats[threat]
    }

    func packageActorIsHostileToPlayer(_ actor: ReferenceKey) -> Bool {
        actorsHostileToPlayer.contains(actor)
    }
}

extension FakePackageWorld {
    func packageSight(of _: ReferenceKey, toward target: ReferenceKey) -> PackageSight {
        sights[target] ?? PackageSight()
    }

    func packageActorRadius(_: ReferenceKey) -> Float {
        radius
    }

    func packageActorTurnsToWarn(_: ReferenceKey, intruder _: ReferenceKey) -> Bool {
        abs(turnLeft ?? 0) <= AggroRadiusRule.lineFacingRadians
    }
}
