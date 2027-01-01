// Deterministic AI procedure machines, one per running procedure. Movement commands
// feed the NPC mover; other acts go to the world as `PackageAction`s.
// docs/skyrim/ai/package-schedules.md, "Procedure machines".

import OpenSkyCombatInterface
public import OpenSkyConditions
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyWorldInterface
import simd

nonisolated enum PackageProcedureState: Equatable, Sendable {
    case ready
    case moving
    case idleStop(secondsRemaining: Float)
    /// An Eat procedure eats where the actor is, until the package ends.
    case eating
    /// The actor sits in its furniture. A sit package is done here.
    case seated
    /// Holds here until a timer, a sense, or another package moves it on.
    case waiting
    /// A find found nothing yet and looks again after this many seconds.
    case searching(retrySeconds: Float)
    /// Waits for the world to finish an act, such as a spoken line.
    case acting(secondsRemaining: Float?)
    /// An Activate at its target waits out the activate action before it activates, and a
    /// UseWeapon waits for its next attack.
    case preparing(secondsRemaining: Float)
    /// An Activate in reach of its target turns to it before the activate action.
    case facing
    /// An Activate waits until its actor sits in the furniture.
    case sittingDown
    /// A sandbox does one activity until its game-hour timer runs out.
    case sandboxing(SandboxActivity)
    /// A sandboxing actor outside its place gets up, and then goes back.
    case leavingPlace
    /// A walk that gave up is asked for again on the next update, to the same point.
    case rewalking(SIMD3<Float>)
    /// The blocked wait after a walk that gave up. The first clock sets its end, in game hours.
    case blocked(untilHours: Double?)
    case complete
    case failed
}

nonisolated enum PackageProcedureCommand: Equatable, Sendable {
    case move(to: SIMD3<Float>)
    /// A static-pathing walk through these points, the last being its goal.
    case moveAlong([SIMD3<Float>])
    /// The gait the next moves use, over the package's own; nil gives it back.
    case pace(LocomotionGait?)
    /// Eat where the actor stands or sits; the world answers with `noFood` or `eats`, or with
    /// nothing while no idle plays.
    case eat(PackageMeal)
    /// Use up a matching item of the actor's inventory; the world answers with `noFood` or
    /// `foodTaken`, or with nothing while the actor cannot eat.
    case takeFood(Package.Target)
    /// Seat the actor in the furniture its package names.
    case sit
    case act(PackageAction)
    /// Send the activate action at this target to the actor's animation.
    case playActivate(ReferenceKey)
    /// Stop walking where the actor is.
    case stop
    /// Stop, and turn once to the heading the place of a Travel asks for.
    case turn(toHeading: Float)
    /// Turn to this heading, unless the actor walks.
    case face(heading: Float)
    /// A sandbox activity's time ran out; the world lets go of what it used.
    case endActivity(SandboxActivity)
    /// A sandbox picks its next activity; the world answers with `activitiesOffered`.
    case seekActivities(SandboxSeatRequest)
    /// A sandbox asks where its centre goes next; the world answers with `nextPlaceFound`.
    case seekNextPlace(after: ReferenceKey)
    /// The actor follows this target on top of its package, and looks at it.
    case pursue(ReferenceKey)
    case endPursuit(ReferenceKey)
    /// A sandbox picked this seat; the world answers with `seatOffered`.
    case reserveSeat(furniture: ReferenceKey, index: Int)
}

nonisolated extension PackageProcedureCommand {
    var isMove: Bool {
        switch self {
        case .move, .moveAlong: true
        default: false
        }
    }
}

nonisolated public enum PackageProcedureEvent: Equatable, Sendable {
    case arrived
    /// A sandbox walk ended because the idle runtime gave the actor an idle marker.
    case arrivedAtIdleMarker
    /// The actor sits in the seat of its activity now.
    case seated
    /// The actor faces the target of its Activate now.
    case faced
    /// Where the target of an Activate stands now.
    case targetMoved(SIMD3<Float>)
    /// What became of the place a sandboxing actor got up from.
    case placeLeft(SandboxPlaceHold)
    /// The entry of the actor's seat hung, and whether the seat is still the actor's.
    case seatLeft(SandboxPlaceHold)
    /// There is no food to eat.
    case noFood
    /// The actor used up this item of its inventory, and eats it.
    case foodTaken(FormID)
    /// The idle of the meal plays.
    case eats
    /// The game put the actor at its package's place, so a sandbox picks again.
    case placedByGame
    /// A pursuit begins on top of the actor's package, and ends with the actor at a point.
    case interrupted
    case resumed(at: SIMD3<Float>)
    case movementFailed
    case tick(Float)
    /// Where the actor stands while its last step is tested again, and whether it is in the
    /// seat of that step.
    case repeated(feet: SIMD3<Float>, sits: Bool)
    /// Where the reference of the procedure's place stands, and where the actor stands.
    case placed(SIMD3<Float>, actor: SIMD3<Float>)
    /// The linked reference of the procedure's place is gone.
    case placeLost
    /// The next reference of a sandbox centre's chain, or nil at its end.
    case nextPlaceFound(PackagePlaceStep?)
    case acted(PackageActionResult)
    case sensed(PackageSenses)
    /// The game clock, in game hours since the calendar's start, and where the actor stands.
    case clock(hours: Double, feet: SIMD3<Float>? = nil)
    /// The seats and idle markers a sandbox may use now.
    case activitiesOffered([SandboxOffer])
    /// The seat the world reserved for a sandbox, or nil when it is taken by now.
    case seatOffered(PackageSeat?)
}

/// What one procedure needs, read from its parameters by `PackageProcedureInputs`.
nonisolated public struct PackageProcedureSetup: Equatable, Sendable {
    var kind: PackageProcedureKind
    public var center: SIMD3<Float>
    public var destination: SIMD3<Float>?
    /// The reference the place is near, which the place follows.
    var placeReference: PackagePlaceReference?
    /// The cell or worldspace of a place that is only a point.
    var placeSpace: SceneSpace?
    /// The actor starts in another space than the place.
    var startsElsewhere = false
    /// The location of a place near a reference, which can be read again.
    var linkedPlace: Package.Location?
    /// The place is near a reference that is not in memory, or a link the actor lacks.
    var lacksPlace = false
    /// A UseMagic whose target input names nothing there now.
    var lacksTarget = false
    var radius: Float
    /// Patrol points after the first, in walking order.
    var path: [SIMD3<Float>] = []
    /// The Sky Markers among its points, which a flyer flies to.
    var skyMarkers: [SkyMarker] = []
    /// What the markers of a patrol ask of the walk to them.
    var patrolMarkers: [PatrolMarker] = []
    /// The point a repeatable patrol starts at, and the one its last marker leads back to:
    /// 0 is the destination, 1 the first of `path`.
    var firstStop = 0
    var loopStop: Int?
    var repeats = false
    /// A patrol that walks one smoothed path through all its markers, with no navmesh
    /// (docs/skyrim/ai/static-pathing-patrols.md).
    var staticPathing = false
    var seed: UInt64 = 0
    /// The references it acts on, in order.
    var targets: [ReferenceKey] = []
    /// The reference it follows, flees, or greets.
    var watched: ReferenceKey?
    var topic: FormID?
    /// What a force greet opens with; nil for the actor's normal greeting.
    var greetingTopic: Package.GreetingTopic?
    /// Where a force greet lets the actor stand; near the player it moves with the player.
    var approach: PackagePlace?
    /// The thing a find, a cast, or a shout selects.
    var selector: Package.Target?
    /// A wait's time; zero waits for ever.
    var seconds: Float = 0
    /// Follow's minimum radius; Escort's follow distance.
    var near: Float = 0
    /// Follow's maximum radius, Flee's distance, Orbit's outer radius.
    var far: Float = 0
    var height: Float = 0
    /// Lock rather than unlock; repeat fire; flee from a reference rather than to a place.
    var flag = false
    /// LockDoors with "Warn Before Locking?" off. A procedure without the input warns.
    var skipsWarning = false
    /// UseWeapon's switches and counts.
    var weaponUse: PackageWeaponUse?
    var barrages = WeaponBarrages()
    /// Shout's "Just Headtrack" input.
    var justHeadtracks = false
    /// Where each target stands, when there is more than one; nil for one that is gone.
    var targetPoints: [SIMD3<Float>?] = []
    /// What an Acquire may take, in the order of `targets`.
    var finds: [PackageFind] = []
    var acquireRules = PackageAcquireRules()
    /// Find's "search the actor's own inventory" and "randomise the list".
    var searchesOwnInventory = true
    var shufflesFinds = false
    /// Activate's "Number to Activate", and how many an Acquire takes. Each start of the
    /// procedure counts it anew.
    var activationCount = 1
    /// What an Activate knows of each target; nil for the actor itself.
    var activateTargets: [PackageActivateTarget?] = []
    /// An Activate whose target is furniture uses it: the actor sits instead.
    var sitsInTarget = false
    /// False when the procedure has no place or target to walk to, so it acts where it is.
    var walks = true
    /// What an Eat procedure eats; nil without a food input that names one.
    var meal: PackageMeal?
    /// "Create Fake Food" is off, so an Eat procedure uses up a real item.
    var eatsRealFood = false
    /// The spacing of a Guard procedure's warnings, from the install.
    var guardWarnings = AggroWarningSettings.vanilla
    /// A Find at a whole cell looks at any distance.
    var findsInWholeCell = false
    /// A Guard procedure's SuspiciousOf input; nil is any actor.
    var suspect: Package.Target?
    /// Where a KeepAnEyeOn watches its targets, and where it lets them go.
    var observationArea: PackageWatchArea?
    var pursuitEndArea: PackageWatchArea?
    /// The cell a Guard procedure keeps, when its place names a cell and no reference.
    var areaCell: FormID?
    public var sandbox: PackageSandboxSetup?

    init(
        kind: PackageProcedureKind, center: SIMD3<Float>, destination: SIMD3<Float>? = nil,
        radius: Float = 0
    ) {
        self.kind = kind
        self.center = center
        self.destination = destination
        self.radius = max(0, radius)
    }
}

nonisolated public struct PackageProcedureMachine: Equatable, Sendable {
    static let wanderIdleSeconds: Float = 1
    /// A find that found nothing looks again after a random time in this range
    /// (docs/skyrim/ai/find-procedure.md#how-often-and-the-end).
    static let findRetrySeconds: ClosedRange<Float> = 3 ... 5
    /// How far a watched reference may move before a follower walks again.
    static let followSlack: Float = 128
    /// How close an actor with no loaded body comes to the one it greets.
    static let greetDistance: Float = 150
    /// How near DialogueActivate comes to the player without a place of its own.
    static let talkRadius: Int32 = 128
    /// Its walk paths again when the goal is this far off.
    static let talkRepathDistance: Float = 100
    /// `fFollowStartSprintDistance`: a follower this far behind sprints to catch up.
    static let followSprintDistance: Float = 300

    public let setup: PackageProcedureSetup
    /// A repeatable patrol walks its open chain back to the first marker.
    var walksBack = false
    var state: PackageProcedureState = .ready
    var pathIndex = 0
    /// What a find found, for the object list it fills.
    var found: [PackageFind] = []
    var random: ConditionRandom
    var timer: Float?
    var targetIndex = 0
    /// Where the last move went, so a follower walks again only when its target moved.
    var lastGoal: SIMD3<Float>?
    /// The gait a follower last asked for.
    var pace: LocomotionGait?
    /// Activations this machine made.
    var activations = 0
    /// Where the target of an Activate went after the package began.
    var movedTarget: SIMD3<Float>?
    /// How far a guard's warning of its intruder has come.
    var guardWatch = AggroWatch()
    var barrage = WeaponBarrageProgress()
    /// Seconds since the guard last looked for its intruder.
    var guardSeconds: Float = 0
    /// Whom the guard takes for an intruder now.
    var intruder: ReferenceKey?
    /// Whom the guard may take for an intruder, or whom a KeepAnEyeOn watches; detection
    /// tracks each of them.
    var guardSuspects: [ReferenceKey] = []
    /// Whom a KeepAnEyeOn follows, because it lost it from sight.
    var pursued: ReferenceKey?
    /// The inventory item an Eat procedure used up.
    var takenFood: FormID?
    /// Seconds since the last walk was asked for.
    var walkSeconds: Float = 0
    /// What the path search of a Flee run reads.
    var flight: NavigationFlight?
    var sandbox = SandboxProgress()
    var place = PackagePlaceProgress()

    public var kind: PackageProcedureKind {
        setup.kind
    }

    public var center: SIMD3<Float> {
        place.center ?? setup.center
    }

    var destination: SIMD3<Float>? {
        if let movedTarget {
            return movedTarget
        }
        if targetIndex > 0, setup.targetPoints.indices.contains(targetIndex) {
            return setup.targetPoints[targetIndex]
        }
        return kind == .travel ? place.center ?? setup.destination : setup.destination
    }

    public var radius: Float {
        setup.radius
    }

    var path: [SIMD3<Float>] {
        setup.path
    }

    var repeats: Bool {
        setup.repeats
    }

    var isFinished: Bool {
        state == .complete || state == .failed
    }

    init(setup: PackageProcedureSetup) {
        self.setup = setup
        pathIndex = setup.firstStop
        random = ConditionRandom(seed: setup.seed)
        place.isElsewhere = setup.startsElsewhere
    }

    init(
        kind: PackageProcedureKind,
        center: SIMD3<Float>,
        destination: SIMD3<Float>? = nil,
        radius: Float,
        path: [SIMD3<Float>] = [],
        repeats: Bool = false,
        seed: UInt64
    ) {
        var setup = PackageProcedureSetup(
            kind: kind, center: center, destination: destination, radius: radius
        )
        setup.path = path
        setup.repeats = repeats
        setup.seed = seed
        self.init(setup: setup)
    }

    mutating func handle(_ event: PackageProcedureEvent) -> [PackageProcedureCommand] {
        guard !isFinished else { return hearAfterSuccess(event) }
        switch event {
        case .movementFailed:
            guard state == .moving else { return [] }
            return handleMovementFailure()
        case .arrived:
            guard !waitsForGoal else {
                state = .complete
                return []
            }
            guard state == .moving else { return [] }
            place.walkIsDone = true
            return handleArrival()
        case .arrivedAtIdleMarker:
            return handleArrivalAtIdleMarker()
        case let .tick(delta):
            return advance(by: max(0, delta))
        case let .acted(result):
            return handleResult(result)
        case let .sensed(senses):
            return handleSenses(senses)
        case let .placed(point, actor):
            return handlePlace(point, actor: actor)
        case .placeLost, .clock, .activitiesOffered, .seatOffered, .nextPlaceFound, .seated,
             .placeLeft, .seatLeft, .faced, .targetMoved, .noFood, .foodTaken, .eats, .placedByGame,
             .interrupted, .resumed, .repeated:
            return handlePlaceEvent(event)
        }
    }

    private mutating func advance(by delta: Float) -> [PackageProcedureCommand] {
        if state == .eating {
            return eatAgain()
        }
        guard kind == .sandbox else { return handleTick(delta) }
        return advanceSandbox(by: delta)
    }

    private mutating func handlePlaceEvent(
        _ event: PackageProcedureEvent
    ) -> [PackageProcedureCommand] {
        switch event {
        case let .clock(hours, feet): handleClock(hours, feet: feet)
        case let .activitiesOffered(offers): handleActivityOffers(offers)
        case let .seatOffered(seat): handleSeatOffer(seat)
        case let .nextPlaceFound(step): handleNextPlace(step)
        case .placeLost: handlePlaceLost()
        case .seated: handleSeated()
        case let .placeLeft(hold): handlePlaceLeft(hold)
        case .faced, .targetMoved: handleActivateEvent(event)
        case .placedByGame: handleForcedPick()
        case .interrupted: handleInterruption()
        case let .resumed(feet): handleResumption(at: feet)
        default: handleStayEvent(event)
        }
    }

    /// What happens to an actor that eats, sits, or lies.
    private mutating func handleStayEvent(
        _ event: PackageProcedureEvent
    ) -> [PackageProcedureCommand] {
        switch event {
        case .noFood: handleNoFood()
        case let .foodTaken(food): handleFoodTaken(food)
        case .eats: handleMealIdle()
        case let .repeated(_, sits): sitAgain(sits: sits)
        case let .seatLeft(hold): tryActivitySeatAgain(hold)
        default: []
        }
    }

    mutating func move(to point: SIMD3<Float>) -> [PackageProcedureCommand] {
        state = .moving
        lastGoal = point
        walkSeconds = 0
        place.walkIsDone = false
        return [.move(to: point)]
    }

    mutating func act(_ action: PackageAction) -> [PackageProcedureCommand] {
        state = .acting(secondsRemaining: nil)
        return [.act(action)]
    }

    /// A patrol keeps its point: a blocked walk does not end it
    /// (docs/skyrim/ai/navigation.md#blocked-walks). A static-pathing patrol does not ask
    /// again: it stays idle until the package starts again.
    private mutating func handleMovementFailure() -> [PackageProcedureCommand] {
        if kind == .sandbox {
            return handleFailedSandboxWalk()
        }
        if kind == .keepAnEyeOn || kind == .follow || kind == .followTo {
            // The next update asks for the walk again.
            state = .waiting
            return []
        }
        if kind == .acquire {
            return acquireAfterBlockedWalk()
        }
        state = stateAfterFailedWalk
        return []
    }

    private mutating func handleTick(_ delta: Float) -> [PackageProcedureCommand] {
        guardSeconds += delta
        walkSeconds += delta
        switch state {
        case let .idleStop(remaining):
            guard remaining - delta <= 0 else {
                state = .idleStop(secondsRemaining: remaining - delta)
                return []
            }
            return move(to: nextWanderPoint())
        case let .searching(retry):
            guard retry - delta <= 0 else {
                state = .searching(retrySeconds: retry - delta)
                return []
            }
            // A refused cast asks again where the actor stands.
            return kind == .useMagic ? handleArrival() : start()
        case let .acting(remaining?):
            state = remaining - delta <= 0 ? .complete :
                .acting(secondsRemaining: remaining - delta)
            return []
        case let .preparing(remaining):
            guard remaining - delta <= 0 else {
                state = .preparing(secondsRemaining: remaining - delta)
                return []
            }
            return kind == .useWeapon ? attackWithWeapon() : activateTargetNow()
        case let .rewalking(point):
            return move(to: point)
        case .waiting:
            return handleWait(delta)
        default:
            return []
        }
    }

    private mutating func handleResult(_ result: PackageActionResult) -> [PackageProcedureCommand] {
        guard state == .acting(secondsRemaining: nil) else { return [] }
        if kind == .activate {
            return activationCounted(result)
        }
        if kind == .acquire {
            return acquireAnswered(result)
        }
        if kind == .useWeapon {
            return weaponAnswered(result)
        }
        if kind == .guardArea {
            // The warning timer runs on while the line plays, and no act ends the guard.
            state = .waiting
            return []
        }
        switch result {
        case .done, .activated:
            state = .complete
            return []
        case let .lasts(seconds):
            state = seconds > 0 ? .acting(secondsRemaining: seconds) : .complete
            return []
        case let .found(finds):
            state = finds.isEmpty ? .searching(retrySeconds: findWait()) : .complete
            found = setup.shufflesFinds ? shuffled(finds) : finds
            return []
        case let .retry(seconds):
            state = .searching(retrySeconds: max(seconds, 0))
            return []
        case .failed:
            state = .failed
            return []
        }
    }

    mutating func nextWanderPoint() -> SIMD3<Float> {
        let angleUnit = Float(random.next() & 0xFFFF) / Float(UInt16.max)
        let radiusUnit = Float(random.next() & 0xFFFF) / Float(UInt16.max)
        let angle = angleUnit * 2 * Float.pi
        let distance = radius * radiusUnit.squareRoot()
        return center + SIMD3(cos(angle) * distance, sin(angle) * distance, 0)
    }
}
