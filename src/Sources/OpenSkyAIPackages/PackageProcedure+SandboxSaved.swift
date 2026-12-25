// A sandbox in a save, and how its actor goes on after a load
// (docs/skyrim/ai/sandbox.md#weights).

import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// The activity a save left the actor in.
nonisolated struct SandboxResumption: Equatable, Sendable {
    /// Nil on the walk to the seat or the marker.
    let activity: SandboxActivity?
    let length: Float
    let hoursLeft: Float
    let seat: SavedPackageSandbox.Seat?
    let seatActivity: SandboxActivity?
    let marker: SavedPackageSandbox.Marker?
}

nonisolated extension PackageProcedureMachine {
    func savedSandbox(node: Int) -> SavedPackageSandbox {
        var saved = SavedPackageSandbox(node: node)
        saved.activity = savedActivity
        saved.list = sandbox.offers.map(SavedPackageSandbox.Entry.init)
        saved.listSeconds = max(0, sandbox.offersSecondsLeft)
        saved.usedUp = sandbox.usedUp.sorted()
        for (activity, weight) in sandbox.weights.counters {
            saved.weights[activity.rawValue] = weight
        }
        saved.hours = sandbox.hours
        saved.slotDay = sandbox.slotDay
        saved.meals = sandbox.meals.map { .init(start: $0.start, end: $0.end) }
        saved.nights = sandbox.nights.map { .init(start: $0.start, end: $0.end) }
        saved.servedSlot = sandbox.servedSlot
        return saved
    }

    /// Nil while the actor has no activity and walks to none.
    private var savedActivity: SavedPackageSandbox.Activity? {
        let running = runningActivity
        guard running != nil || sandbox.seat != nil || sandbox.marker != nil else { return nil }
        var saved = SavedPackageSandbox.Activity(name: running?.rawValue)
        saved.length = sandbox.length
        saved.hoursLeft = sandbox.hoursLeft
        saved.seat = sandbox.seat.map {
            SavedPackageSandbox.Seat(
                furniture: $0.furniture, index: $0.index, animation: $0.seat.animationType
            )
        }
        saved.seatUse = sandbox.seatActivity?.rawValue
        if let marker = sandbox.marker, let point = sandbox.markerPoint {
            saved.marker = SavedPackageSandbox.Marker(reference: marker, point: point)
        }
        return saved
    }

    /// The meals and the nights, which an unloaded actor keeps too.
    mutating func restoreSlots(of saved: SavedPackageSandbox) {
        sandbox.slotDay = saved.slotDay
        sandbox.meals = saved.meals.map { SandboxSlot(start: $0.start, end: $0.end) }
        sandbox.nights = saved.nights.map { SandboxSlot(start: $0.start, end: $0.end) }
        sandbox.servedSlot = saved.servedSlot
    }

    /// The actor drops its activity when an object of its list is gone.
    mutating func restore(_ saved: SavedPackageSandbox, gone: Set<ReferenceKey>) {
        sandbox.isRestored = true
        sandbox.hours = saved.hours
        sandbox.offers = saved.list.filter { !gone.contains($0.object) }.map(SandboxOffer.init)
        sandbox.offersSecondsLeft = saved.listSeconds
        sandbox.usedUp = Set(saved.usedUp)
        for (name, weight) in saved.weights {
            if let activity = SandboxActivity(rawValue: name) {
                sandbox.weights.counters[activity] = weight
            }
        }
        guard let activity = saved.activity, gone.isEmpty else { return }
        sandbox.resumes = SandboxResumption(
            activity: activity.name.flatMap(SandboxActivity.init(rawValue:)),
            length: activity.length,
            hoursLeft: activity.hoursLeft, seat: activity.seat,
            seatActivity: activity.seatUse.flatMap(SandboxActivity.init(rawValue:)),
            marker: activity.marker
        )
    }

    /// The actor takes its seat or its marker again, and goes on with the hours it had left.
    mutating func resumeSandbox() -> [PackageProcedureCommand] {
        guard let resumes = sandbox.resumes else { return startSandbox() }
        if let seat = resumes.seat {
            state = .ready
            sandbox.seatActivity = resumes.seatActivity
            return chainCommands
                + [.reserveSeat(furniture: seat.furniture, index: seat.index)]
        }
        if let marker = resumes.marker {
            sandbox.marker = marker.reference
            sandbox.markerPoint = marker.point
            return chainCommands + move(to: marker.point)
        }
        guard let activity = resumes.activity else { return startSandbox() }
        return chainCommands + beginSandboxActivity(activity)
    }
}

nonisolated extension SavedPackageSandbox {
    /// What the list and the activity use.
    var objects: [ReferenceKey] {
        list.map(\.object)
            + [activity?.seat?.furniture, activity?.marker?.reference].compactMap(\.self)
    }
}

nonisolated extension SavedPackageSandbox.Entry {
    fileprivate var object: ReferenceKey {
        switch self {
        case let .seat(seat): seat.furniture
        case let .marker(marker): marker.reference
        }
    }

    fileprivate init(_ offer: SandboxOffer) {
        switch offer {
        case let .seat(furniture, index, animation, isSpecial):
            self = .seat(SavedPackageSandbox.Seat(
                furniture: furniture, index: index, animation: animation, isSpecial: isSpecial
            ))
        case let .idleMarker(marker, position):
            self = .marker(SavedPackageSandbox.Marker(reference: marker, point: position))
        }
    }
}

nonisolated extension SandboxOffer {
    fileprivate init(_ saved: SavedPackageSandbox.Entry) {
        switch saved {
        case let .seat(seat):
            self = .seat(
                furniture: seat.furniture, index: seat.index, animation: seat.animation,
                isSpecial: seat.isSpecial
            )
        case let .marker(marker):
            self = .idleMarker(marker.reference, position: marker.point)
        }
    }
}
