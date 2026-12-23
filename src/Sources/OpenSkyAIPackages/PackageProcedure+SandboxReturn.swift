// A sandboxing actor that finds itself outside its place gets up, and goes back to the seat,
// bed, or idle marker it used (docs/skyrim/ai/sandbox.md#a-centre-that-moves).

public import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// The seat or idle marker of a sandbox activity.
nonisolated public enum SandboxHeldPlace: Equatable, Sendable {
    case seat(PackageSeat)
    case idleMarker(ReferenceKey, at: SIMD3<Float>)

    var point: SIMD3<Float> {
        switch self {
        case let .seat(seat): seat.seat.root
        case let .idleMarker(_, point): point
        }
    }
}

/// What the world says about a place its actor got up from.
nonisolated public enum SandboxPlaceHold: Equatable, Sendable {
    /// The exit clip still runs.
    case gettingUp
    /// The actor stands, and the place is still its own.
    case held
    case lost
}

/// The activity an actor goes back to: it runs again with a new clock of the same length.
nonisolated struct SandboxReturn: Equatable, Sendable {
    let activity: SandboxActivity
    let length: Float
    let place: SandboxHeldPlace
    /// The last of the two paths that replace each other went to the centre.
    var headsForCentre = false
}

nonisolated extension PackageProcedureMachine {
    /// The height difference a small place allows.
    private static let smallestHeightLimit: Float = 100

    /// Inside the place: the flat distance has nothing added.
    func isInPlace(_ point: SIMD3<Float>) -> Bool {
        guard !place.isElsewhere else { return false }
        let settings = sandboxSetup.settings
        let offset = point - center
        return simd_length(SIMD2(offset.x, offset.y)) <= searchRadius
            && abs(offset.z) <= max(searchRadius, Self.smallestHeightLimit)
            && offset.z >= settings.cylinderBottom && offset.z <= settings.cylinderTop
    }

    /// A goal further out than this is given up.
    func isNearPlace(_ point: SIMD3<Float>) -> Bool {
        simd_distance(point, center) <= searchRadius + sandboxSetup.settings.radiusHysteresis
    }

    /// The place the actor got up from, while the world must say what became of it.
    var placeLeft: SandboxHeldPlace? {
        state == .leavingPlace ? sandbox.goesBack?.place : nil
    }

    /// The running activity of an actor outside its place ends. Nil while the actor is
    /// inside, walks, sits down, or eats on its seat, and after a walk that failed.
    mutating func leavePlaceWhenOutside() -> [PackageProcedureCommand]? {
        guard
            case let .sandboxing(activity) = state, sandbox.clockRuns, !sandbox.walkFailed,
            let feet = sandbox.feet, !isInPlace(feet), !isBackInReach(feet)
        else { return nil }
        if let seat = sandbox.seat {
            guard activity != .eatStanding, !isInPlace(seat.seat.root) else { return nil }
            return getUp(from: .seat(seat), activity: activity)
        }
        if activity == .idleMarker, let marker = sandbox.marker {
            return getUp(
                from: .idleMarker(marker, at: sandbox.markerPoint ?? feet), activity: activity
            )
        }
        let commands = endSandboxActivity(activity)
        return commands + seekActivities()
    }

    private mutating func getUp(
        from place: SandboxHeldPlace, activity: SandboxActivity
    ) -> [PackageProcedureCommand] {
        sandbox.goesBack = SandboxReturn(
            activity: activity, length: sandbox.length, place: place
        )
        let commands = endSandboxActivity(activity)
        state = .leavingPlace
        return commands
    }

    /// Once the actor stands it goes back at once. The paths to a place too far out and to
    /// the centre replace each other until the actor loses the place.
    mutating func handlePlaceLeft(_ hold: SandboxPlaceHold) -> [PackageProcedureCommand] {
        guard state == .leavingPlace, let back = sandbox.goesBack, hold != .gettingUp else {
            return []
        }
        guard hold == .held else { return pickAfterLosingPlace() }
        guard !place.isElsewhere, isNearPlace(back.place.point) else {
            sandbox.goesBack?.headsForCentre.toggle()
            return [.move(to: back.headsForCentre ? back.place.point : center)]
        }
        switch back.place {
        case let .seat(seat):
            state = .ready
            sandbox.seatActivity = back.activity
            return [.reserveSeat(furniture: seat.furniture, index: seat.index)]
        case let .idleMarker(marker, point):
            sandbox.marker = marker
            sandbox.markerPoint = point
            return move(to: point)
        }
    }

    /// The game has forgotten the old place by now, so the new list can hold it again.
    mutating func pickAfterLosingPlace() -> [PackageProcedureCommand] {
        sandbox.goesBack = nil
        sandbox.seatActivity = nil
        sandbox.lastSeat = nil
        sandbox.offersSecondsLeft = 0
        return [.stop] + seekActivities()
    }
}
