// The walks a flying actor's package asks for become flights, or wait until it is down. The dragon
// flight reads where the
// package sends the actor and reports back when it got there. See
// docs/skyrim/world/dragon-flight.md.

public import OpenSkyFormatsESM
import OpenSkyPhysics
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension PackageCoordinator {
    public func flightTarget(of actor: ReferenceKey) -> PackageFlightTarget? {
        movement.flightTarget(of: actor)
    }

    /// The package's preferred speed is a run. Without one a dragon flies its path at walk speed.
    public func fliesAtRun(_ actor: ReferenceKey) -> Bool {
        movement.flights[actor]?.isRun == true
    }

    /// The flight reached the target, so the procedure's walk ends there. Only once.
    public func flightArrived(_ actor: ReferenceKey) {
        if let rest = movement.takeMarkersAhead(of: actor) {
            requestMove(actor, along: rest)
        } else if movement.arrive(actor) {
            movementSettled(actor: actor, reason: .arrival)
        }
    }
}

/// The last place a flying actor's package sent it. It stays after arrival, so a
/// perched dragon stays on its perch when the package ends.
nonisolated struct PackageFlight: Equatable, Sendable {
    var target: PackageFlightTarget
    /// Where a perch target's seat is.
    var perchFeet: SIMD3<Float>?
    var arrived = false
    /// The markers still ahead on a static-pathing patrol, flown one at a time.
    var ahead: [SIMD3<Float>] = []
    var isRun = false
}

/// What a walk of its package makes of a flyer.
nonisolated enum PackageFlyerOrder: Equatable, Sendable {
    /// It flies there, and takes off first when it is down.
    case fly
    /// It walks there.
    case walk
    /// It comes down first: it lands, or leaves its perch.
    case comeDown
    /// It keeps the flight it has. The step asks again in the next update.
    case wait

    /// Travel and Patrol by the phase (docs/skyrim/world/dragon-package-flight.md#travel).
    static func of(
        _ kind: PackageProcedureKind?, toSkyMarker: Bool, in phase: DragonFlightPhase
    ) -> Self {
        switch (kind, phase) {
        case (.travel, .grounded): .walk
        case (.travel, .perched): .comeDown
        case (.travel, _): toSkyMarker ? .wait : .comeDown
        case (.patrol, _) where toSkyMarker: .fly
        case (.patrol, .grounded): .walk
        case (.patrol, .cruising), (.patrol, .hovering): .comeDown
        case (.patrol, .takingOff), (.patrol, .landing): .wait
        default: .fly
        }
    }
}

extension PackageCoordinator.CommandSteps {
    /// During the clips a dead or missing target fails nothing.
    func grabSenses(
        of actor: ReferenceKey, machine: PackageProcedureMachine
    ) -> PackageSenses? {
        guard
            let world = host.world, let target = machine.setup.targets.first,
            let feet = world.packageActorPosition(actor)
        else { return nil }
        var senses = PackageSenses(actor: feet, watched: nil)
        senses.hasLostGrabTarget = world.packageActorFlightPhase(actor) != .acting
            && world.packageGrabTargetIsLost(target)
        return senses
    }
}

extension PackageMovement {
    /// A FlightGrab does nothing for an actor that cannot fly, and never walks.
    func grabsWithoutWings(_ actor: ReferenceKey, _ execution: PackageOverrideExecution?) -> Bool {
        let runner = execution?.runner
        guard let node = runner?.mover, runner?.running[node]?.machine.kind == .flightGrab
        else { return false }
        waiting[actor] = nil
        return true
    }

    func flightTarget(of actor: ReferenceKey) -> PackageFlightTarget? {
        flights[actor]?.target
    }

    /// Gives a flyer's walk to its flight. False when the flyer is to walk.
    func fly(
        _ actor: ReferenceKey, along points: [SIMD3<Float>],
        for execution: PackageOverrideExecution?
    ) -> Bool {
        guard let world, let point = points.first else { return true }
        let runner = execution?.runner
        let step = runner?.mover.flatMap { runner?.running[$0]?.machine.setup }
        let seat = runner?.running.values.lazy.compactMap(\.setup.seat).first
        let isNear = step?.kind != .orbit && step?.kind != .hover && step?.kind != .flightGrab
        if seat == nil, isNear, staysOnPerch(actor, near: point) {
            waiting[actor] = nil
            settled(actor, .arrival)
            return true
        }
        let marker = step?.skyMarkers.first { $0.point == point }
        let isSkyMarker = marker != nil || step?.kind == .travel
            && step?.placeReference.map { world.packageIsSkyMarker($0.key) } == true
        let phase = world.packageActorFlightPhase(actor)
        switch PackageFlyerOrder.of(step?.kind, toSkyMarker: isSkyMarker, in: phase) {
        case .walk:
            flights[actor] = PackageFlight(target: .ground)
            return false
        case .comeDown:
            flights[actor] = PackageFlight(target: .ground)
            queue(actor, along: points)
        case .wait:
            if flights[actor] == nil, step?.kind == .travel {
                flights[actor] = world.packageActorPosition(actor)
                    .map { PackageFlight(target: .point($0)) }
            }
            queue(actor, along: points)
        case .fly:
            waiting[actor] = nil
            let target = seat.map { PackageFlightTarget.perch($0.furniture) }
                ?? marker.map { .skyMarker($0, radius: step?.radius ?? 0) }
                ?? target(at: point, of: step)
            flights[actor] = PackageFlight(
                target: target, perchFeet: seat?.seat.root, ahead: Array(points.dropFirst()),
                // An orbit keeps the speed the dragon had.
                isRun: step?.kind == .orbit
                    ? flights[actor]?.isRun == true : execution?.gait == .run
            )
        }
        return true
    }

    private func target(
        at point: SIMD3<Float>, of step: PackageProcedureSetup?
    ) -> PackageFlightTarget {
        guard let step else { return .point(point) }
        switch step.kind {
        case .orbit:
            return .orbit(PackageOrbit(center: point, radii: step.near, step.far))
        case .hover: return .hover(point, radius: step.radius)
        case .flightGrab:
            guard let target = step.targets.first else { return .point(point) }
            grabs += 1
            return .grab(PackageGrab(target: target, skipsLandTests: step.flag, serial: grabs))
        default: return .point(point)
        }
    }

    /// A perched dragon whose next walk ends by its perch, as a shout from the tower,
    /// stays perched and has arrived at once.
    private func staysOnPerch(_ actor: ReferenceKey, near point: SIMD3<Float>) -> Bool {
        guard let current = flights[actor], current.arrived, let perch = current.perchFeet
        else { return false }
        return simd_length(SIMD2(point.x - perch.x, point.y - perch.y)) < Self.perchReach
    }

    /// The markers after the one just reached on a static-pathing patrol.
    func takeMarkersAhead(of actor: ReferenceKey) -> [SIMD3<Float>]? {
        guard let flight = flights[actor], !flight.arrived, !flight.ahead.isEmpty
        else { return nil }
        flights[actor]?.ahead = []
        return flight.ahead
    }

    /// True the first time the flight reaches its target.
    func arrive(_ actor: ReferenceKey) -> Bool {
        guard flights[actor]?.arrived == false else { return false }
        flights[actor]?.arrived = true
        return true
    }
}
