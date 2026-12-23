// The cheap version of each package procedure, for an actor at the Middle-low or Low process
// level (docs/skyrim/ai/ai-process-levels.md#procedures-by-level).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface

/// How a cheap procedure ended in an update.
nonisolated enum OffscreenEnd: Equatable, Sendable {
    case success
    case failure
}

/// One update of one actor's procedures. It moves the actor in `session` and spends the real
/// seconds since the last update on walks.
@MainActor
struct OffscreenStepper {
    /// How near an actor walks to its bed or chair, and to an idle marker.
    static let seatRadius: Float = 50
    static let idleMarkerRadius: Float = 25

    let world: any OffscreenScheduleWorld
    var session: OffscreenTreeSession
    var objectLists: [Int8: [PackageFind]] = [:]
    /// Time that passes at once, in a rest or a fast travel.
    let skip: PackageTimeSkip?
    /// The real seconds since the last update, and those the actor may still walk.
    let elapsed: Float
    var seconds: Float
    let speed: Float
    var walk: OffscreenWalk?
    /// A procedure asked for the walk in this update.
    var keepsWalk = false
    /// The actor was put straight at a place.
    var wasPut = false

    init(
        world: any OffscreenScheduleWorld, session: OffscreenTreeSession, elapsed: Float,
        speed: Float, walk: OffscreenWalk?, skip: PackageTimeSkip? = nil
    ) {
        self.world = world
        self.session = session
        self.skip = skip
        self.elapsed = skip?.timerSeconds ?? elapsed
        seconds = skip?.walkSeconds ?? elapsed
        self.speed = speed
        self.walk = walk
    }

    var here: OffscreenPlace {
        get { session.actor.place }
        set { session.actor.place = newValue }
    }

    /// Nil while the procedure goes on.
    mutating func step(
        _ machine: inout PackageProcedureMachine, leaf: PackageProcedureLeaf
    ) -> OffscreenEnd? {
        switch leaf.kind {
        case .travel: travel(leaf)
        case .sandbox: sandbox(machine, leaf: leaf)
        case .wander: stayInPlace(leaf)
        case .sleep, .sit: goToTarget(machine, leaf: leaf, within: Self.seatRadius)
        case .useIdleMarker: goToTarget(machine, leaf: leaf, within: Self.idleMarkerRadius)
        case .eat: eat(machine)
        case .patrol: patrol(&machine, leaf: leaf)
        case .wait: wait(&machine)
        case .follow, .followTo: follow(machine, leaf: leaf)
        case .escort: escort(machine, leaf: leaf)
        case .useMagic, .shout, .useWeapon: goToPlace(leaf, needsPlace: leaf.kind == .useMagic)
        default: act(&machine, leaf: leaf)
        }
    }

    private mutating func act(
        _ machine: inout PackageProcedureMachine, leaf: PackageProcedureLeaf
    ) -> OffscreenEnd? {
        switch leaf.kind {
        case .activate, .acquire: activate(&machine, leaf: leaf)
        case .find: find(&machine)
        case .say: say(machine)
        case .forceGreet, .dialogueActivate: greet(machine)
        case .lockDoors, .unlockDoors: setDoorsLocked(leaf.kind == .lockDoors, machine: machine)
        case .flee: flee(leaf)
        case .holdPosition:
            session.place(of: leaf, objectLists: objectLists) == nil ? .failure : nil
        case .unsupported: .failure
        default: nil
        }
    }

    // MARK: - Walks

    /// Walks on to `goal` and stops within `radius` of it. True once the path ended there.
    /// A new path is asked for, and the walk starts at the next update.
    @discardableResult
    mutating func go(to goal: OffscreenPlace, within radius: Float) -> Bool {
        keepsWalk = true
        var current = walk ?? OffscreenWalk(to: goal, within: radius)
        if !current.leads(to: goal) || current.path == .noRoute {
            current = OffscreenWalk(to: goal, within: radius)
        }
        // The levels do not change in a skip, so a walk goes on inside the loaded cells.
        let left = current.advance(&here, by: speed * seconds) { [world, skip] place in
            skip == nil && world.isLoaded(place)
        }
        guard let left else {
            if case .points = current.path {
                seconds = 0
            }
            walk = current
            return false
        }
        seconds = speed > 0 ? left / speed : 0
        walk = nil
        return true
    }

    /// True when no path can start where the actor stands, so a Travel or a Sandbox puts it
    /// straight at its goal (docs/skyrim/ai/npc-door-travel.md#the-route-and-the-door).
    private var isOffNavmesh: Bool {
        if case .points? = walk?.path {
            return false
        }
        guard case .exterior = here.location else { return false }
        return !world.packageActorFlies(session.actor.key) && !world.hasOffscreenNavmesh(at: here)
    }

    mutating func put(at goal: OffscreenPlace) {
        let heading = goal.heading ?? here.heading
        here = goal
        here.heading = heading
        walk = nil
        wasPut = true
    }

    /// A heading marker or an idle marker turns the actor that arrived.
    mutating func face(_ goal: OffscreenPlace) {
        here.heading = goal.heading ?? here.heading
    }

    // MARK: - Procedures that go to a place

    private mutating func travel(_ leaf: PackageProcedureLeaf) -> OffscreenEnd? {
        guard let place = session.place(of: leaf, objectLists: objectLists) else {
            return withoutPlace(leaf)
        }
        guard !here.isInside(place) else {
            face(place)
            return .success
        }
        if isOffNavmesh {
            put(at: place)
        } else {
            go(to: place, within: walkRadius(of: place))
        }
        return nil
    }

    /// Only a place near a reference can be missing. Any other one that OpenSky cannot find
    /// is where the actor stands, as in the full version.
    private func withoutPlace(_ leaf: PackageProcedureLeaf) -> OffscreenEnd {
        let kind = session.location(of: leaf)?.kind
        return kind == .nearReference || kind == .nearLinkedReference ? .failure : .success
    }

    /// A whole cell is no radius to stop at.
    private func walkRadius(of place: OffscreenPlace) -> Float {
        place.radius < OffscreenPlace.wholeCell ? place.reach : 0
    }

    private mutating func sandbox(
        _ machine: PackageProcedureMachine, leaf: PackageProcedureLeaf
    ) -> OffscreenEnd? {
        guard let place = session.place(of: leaf, objectLists: objectLists) else {
            return withoutPlace(leaf) == .failure ? .failure : nil
        }
        var centre = place
        // The centre may have moved on along its chain while the actor was loaded.
        if
            let reference = machine.place.reference,
            let moved = world.offscreenTarget(reference.key)?.place
        {
            centre = moved
            centre.radius = place.radius
        }
        guard !here.isInside(centre) else { return nil }
        if isOffNavmesh || (here.sharesCell(with: centre) && !world.isLoaded(centre)) {
            put(at: centre)
        } else {
            go(to: centre, within: max(walkRadius(of: centre), OffscreenWalk.smallestRadius))
        }
        return nil
    }

    private mutating func stayInPlace(_ leaf: PackageProcedureLeaf) -> OffscreenEnd? {
        guard
            let place = session.place(of: leaf, objectLists: objectLists),
            !here.isInside(place)
        else { return nil }
        go(to: place, within: walkRadius(of: place))
        return nil
    }

    private mutating func goToPlace(
        _ leaf: PackageProcedureLeaf, needsPlace: Bool
    ) -> OffscreenEnd? {
        guard session.place(of: leaf, objectLists: objectLists) != nil else {
            return needsPlace ? .failure : nil
        }
        return stayInPlace(leaf)
    }

    /// It ends when the actor is in its flee place, or has none.
    private mutating func flee(_ leaf: PackageProcedureLeaf) -> OffscreenEnd? {
        guard
            let place = session.place(of: leaf, objectLists: objectLists),
            !here.isInside(place)
        else { return .success }
        go(to: place, within: walkRadius(of: place))
        return nil
    }

    private mutating func goToTarget(
        _ machine: PackageProcedureMachine, leaf: PackageProcedureLeaf, within radius: Float
    ) -> OffscreenEnd? {
        guard
            let key = targets(of: machine, leaf: leaf).first,
            let target = world.offscreenTarget(key)
        else { return nil }
        guard !here.isInside(target.place, within: radius) else {
            face(target.place)
            return nil
        }
        go(to: target.place, within: radius)
        return nil
    }

    func targets(
        of machine: PackageProcedureMachine, leaf: PackageProcedureLeaf
    ) -> [ReferenceKey] {
        guard machine.setup.targets.isEmpty else { return machine.setup.targets }
        return session.target(of: leaf).flatMap(session.reference(of:)).map { [$0] } ?? []
    }

    // MARK: - Procedures with a time or a path

    private func eat(_ machine: PackageProcedureMachine) -> OffscreenEnd {
        let setup = machine.setup
        let hasFood = setup.eatsRealFood ? setup.selector != nil : setup.meal != nil
        return hasFood ? .success : .failure
    }

    /// The time runs from the update that starts the wait.
    private func wait(_ machine: inout PackageProcedureMachine) -> OffscreenEnd? {
        guard machine.state == .waiting else {
            machine.state = .waiting
            machine.timer = machine
                .timer ?? (machine.setup.seconds > 0 ? machine.setup.seconds : nil)
            return nil
        }
        let time = machine.timer ?? (skip == nil ? nil : Self.skippedWaitSeconds)
        guard let left = time.map({ $0 - elapsed }) else { return nil }
        machine.timer = left
        return left <= 0 ? .success : nil
    }

    /// Walks from marker to marker and waits at each. Time left over goes into the next ones.
    private mutating func patrol(
        _ machine: inout PackageProcedureMachine, leaf: PackageProcedureLeaf
    ) -> OffscreenEnd? {
        guard skip == nil else { return skipPatrol(&machine, leaf: leaf) }
        guard
            machine.setup.destination != nil,
            let stops = session.target(of: leaf)
                .map({ world.offscreenPatrol(from: $0, actor: session.actor) }), !stops.isEmpty
        else { return .failure }
        for _ in 0 ..< PackageCoordinator.maxStepDepth {
            guard let stop = stops.first(where: { $0.place.point == machine.patrolGoal }) else {
                return .failure
            }
            if let left = machine.timer {
                machine.timer = left - seconds
                guard left <= seconds else {
                    seconds = 0
                    return nil
                }
                seconds -= left
                machine.timer = nil
                guard machine.goToNextStop() else { return .success }
            } else if
                here.isInside(stop.place, within: OffscreenWalk.smallestRadius)
                || go(to: stop.place, within: OffscreenWalk.smallestRadius)
            {
                face(stop.place)
                machine.timer = stop.seconds
            } else {
                return nil
            }
        }
        return nil
    }
}

nonisolated extension PackageProcedureMachine {
    /// Turns a patrol to its next marker. False when it walked its last one.
    mutating func goToNextStop() -> Bool {
        if pathIndex < path.count {
            pathIndex += 1
            return true
        }
        guard repeats, !path.isEmpty else { return false }
        pathIndex = 0
        laps += 1
        return true
    }
}
