// How a sandbox chooses its next activity: it asks the world what is free in its area,
// picks one by weight, and walks there. docs/skyrim/ai/sandbox.md.

import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd

/// One seat of one piece of furniture.
nonisolated struct SandboxSeatPlace: Equatable, Sendable {
    let furniture: ReferenceKey
    let index: Int
}

/// One entry of the list a sandbox picks from.
nonisolated struct SandboxCandidate: Equatable, Sendable {
    let activity: SandboxActivity
    var seat: SandboxSeatPlace?
    var marker: ReferenceKey?
    var position: SIMD3<Float>?
}

/// A counter for each activity. The one just used is rare for a while, and one not used
/// for long becomes likely.
nonisolated struct SandboxWeights: Equatable, Sendable {
    static let start = 128
    static let highest = 255
    /// What a meal or a night gives the activity it is for.
    static let slotWeight = 100_000
    static let standingMealWeight = 100

    var counters: [SandboxActivity: Int] = [:]

    subscript(activity: SandboxActivity) -> Int {
        counters[activity] ?? Self.start
    }

    mutating func picked(_ activity: SandboxActivity) {
        for other in SandboxActivity.allCases {
            counters[other] = min(Self.highest, self[other] + 1)
        }
        counters[activity] = 1
    }
}

nonisolated extension PackageProcedureMachine {
    /// What a package radius of 0 searches.
    static let unlimitedSearchRadius: Float = 6000
    /// How long one list of activities serves.
    static let listSeconds: ClosedRange<Float> = 3 ... 6

    var searchRadius: Float {
        radius > 0 ? radius : Self.unlimitedSearchRadius
    }

    var seatRequest: SandboxSeatRequest {
        let sandboxSetup = sandboxSetup
        let settings = sandboxSetup.settings
        var request = SandboxSeatRequest(
            center: center, radius: searchRadius,
            height: settings.cylinderBottom ... max(settings.cylinderBottom, settings.cylinderTop),
            sits: sandboxSetup.sits, sleeps: sandboxSetup.sleeps,
            usesSpecialFurniture: sandboxSetup.usesSpecialFurniture
        )
        request.eats = sandboxSetup.eats
        request.usesIdleMarkers = sandboxSetup.usesIdleMarkers
        request.markerStep = settings.interMarkerMinDistance
        request.isRetest = sandbox.offersSecondsLeft > 0
        return request
    }

    /// Asks the world what is free; `handleActivityOffers` gets the answer.
    mutating func seekActivities() -> [PackageProcedureCommand] {
        state = .ready
        sandbox.wander = nil
        sandbox.returnsToCentre = false
        sandbox.walkFailed = false
        sandbox.resumes = nil
        return [.seekActivities(seatRequest)]
    }

    /// Picks one candidate by weight and goes to it. A place in another space offers no
    /// seat and no marker.
    mutating func handleActivityOffers(_ offers: [SandboxOffer]) -> [PackageProcedureCommand] {
        guard kind == .sandbox, state == .ready else { return [] }
        let candidates = sandboxCandidates(place.isElsewhere ? [] : listed(offers))
        let weights = zip(candidates, candidateWeights(candidates)).map { candidate, weight in
            sandbox.failedMeals.contains(candidate) || isUsedUp(candidate) ? 0 : weight
        }
        sandbox.unreached = nil
        sandbox.servedSlot = (mealSlot ?? nightSlot)?.start ?? sandbox.servedSlot
        guard let choice = pick(from: candidates, weights: weights) else {
            return wanderFromOutside() ?? beginSandboxActivity(.wandering)
        }
        sandbox.weights.picked(choice.activity)
        sandbox.lastSeat = choice.seat
        if let seat = choice.seat {
            sandbox.seatActivity = choice.activity
            return [.reserveSeat(furniture: seat.furniture, index: seat.index)]
        }
        if let marker = choice.marker, let position = choice.position {
            sandbox.marker = marker
            sandbox.markerPoint = position
            return move(to: position)
        }
        if choice.activity == .wandering, let walk = wanderFromOutside() {
            return walk
        }
        return choice.activity == .eatStanding
            ? beginSandboxActivity(.eatStanding) : move(to: nextSandboxWanderPoint())
    }

    /// The last list while it lives, without what is not free or not inside now, and with the
    /// present place of the rest; else a new list.
    private mutating func listed(_ free: [SandboxOffer]) -> [SandboxOffer] {
        guard sandbox.offersSecondsLeft <= 0 else {
            return sandbox.offers.compactMap { old in free.first { $0.isSameEntry(as: old) } }
        }
        sandbox.failedMeals = []
        sandbox.usedUp = []
        let life = Self.listSeconds
        sandbox.offersSecondsLeft = life.lowerBound
            + (life.upperBound - life.lowerBound) * randomUnit()
        sandbox.offers = free
        return free
    }

    /// The object of the present activity gets no weight until the list is built again.
    mutating func useUpPlace() {
        guard let object = sandbox.seat?.furniture ?? sandbox.marker else { return }
        sandbox.usedUp.insert(object)
    }

    /// After a failed walk to a seat or an idle marker the actor picks another activity at once.
    /// After one to its area it waits, and after any other it wanders where it stands.
    mutating func handleFailedSandboxWalk() -> [PackageProcedureCommand] {
        if sandbox.returnsToCentre {
            state = .blocked(untilHours: nil)
            return []
        }
        guard sandbox.seat != nil || sandbox.marker != nil else {
            sandbox.walkFailed = true
            return walksWhileWandering
                ? standWhileWandering() : beginSandboxActivity(.wandering)
        }
        useUpPlace()
        sandbox.unreached = sandbox.seat?.furniture ?? sandbox.marker
        return leaveSandboxPlace() + seekActivities()
    }

    private func isUsedUp(_ candidate: SandboxCandidate) -> Bool {
        guard let object = candidate.seat?.furniture ?? candidate.marker else { return false }
        return sandbox.usedUp.contains(object) || sandbox.unreached == object
    }

    func sandboxCandidates(_ offers: [SandboxOffer]) -> [SandboxCandidate] {
        let allowed = sandboxSetup
        var list = offers.flatMap { offer -> [SandboxCandidate] in
            switch offer {
            case let .seat(furniture, index, animation, isSpecial):
                let seat = SandboxSeatPlace(furniture: furniture, index: index)
                return seatActivities(animation: animation, isSpecial: isSpecial)
                    .filter { seat != sandbox.lastSeat || changesUse(to: $0) }
                    .map { SandboxCandidate(activity: $0, seat: seat) }
            case let .idleMarker(marker, position):
                return [SandboxCandidate(
                    activity: .idleMarker, marker: marker, position: position
                )]
            }
        }
        if allowed.eats {
            list.append(SandboxCandidate(activity: .eatStanding))
        }
        if allowed.wanders {
            list.append(SandboxCandidate(activity: .wandering))
        }
        return list
    }

    private func seatActivities(animation: UInt16, isSpecial: Bool) -> [SandboxActivity] {
        let allowed = sandboxSetup
        if isSpecial {
            return allowed.usesSpecialFurniture ? [.furniture] : []
        }
        switch animation {
        case FurnitureSeat.sleepAnimation:
            return allowed.sleeps ? [.sleeping] : []
        case FurnitureSeat.sitAnimation:
            return (allowed.sits ? [.sitting] : []) + (allowed.eats ? [.eatSitting] : [])
        default:
            return allowed.sits ? [.furniture] : []
        }
    }

    /// The chair just used stays in the list only to eat on it after sitting, or to sit on
    /// after a meal.
    private func changesUse(to activity: SandboxActivity) -> Bool {
        switch activity {
        case .sitting: sandbox.lastActivity == .eatSitting
        case .eatSitting: sandbox.lastActivity == .sitting
        default: false
        }
    }

    /// The counters, or the slot's weights when a slot is on and has a place to use.
    func candidateWeights(_ candidates: [SandboxCandidate]) -> [Int] {
        let kinds = candidates.map(\.activity)
        if mealSlot != nil, kinds.contains(.eatSitting) {
            return kinds.map { kind in
                switch kind {
                case .eatSitting: SandboxWeights.slotWeight
                case .eatStanding: SandboxWeights.standingMealWeight
                default: 1
                }
            }
        }
        if nightSlot != nil, kinds.contains(.sleeping) {
            return kinds.map { $0 == .sleeping ? SandboxWeights.slotWeight : 1 }
        }
        return kinds.map { sandbox.weights[$0] }
    }

    private mutating func pick(
        from candidates: [SandboxCandidate], weights: [Int]
    ) -> SandboxCandidate? {
        let total = weights.reduce(0, +)
        guard total > 0 else { return nil }
        var roll = Int(random.next() % UInt64(total))
        for (candidate, weight) in zip(candidates, weights) {
            guard roll >= weight else { return candidate }
            roll -= weight
        }
        return candidates.last
    }

    /// Walks to the reserved seat, or wanders when another actor was faster.
    mutating func handleSeatOffer(_ seat: PackageSeat?) -> [PackageProcedureCommand] {
        guard kind == .sandbox, state == .ready else { return [] }
        guard let seat else {
            guard sandbox.goesBack == nil else { return pickAfterLosingPlace() }
            sandbox.seatActivity = nil
            guard sandbox.resumes == nil else { return seekActivities() }
            sandbox.offersSecondsLeft = 0
            return sandboxSetup.wanders
                ? move(to: nextSandboxWanderPoint()) : beginSandboxActivity(.wandering)
        }
        sandbox.seat = seat
        return move(to: seat.seat.root)
    }

    /// At the seat: sit down for the activity's time.
    mutating func sitInSandboxSeat(_ seat: PackageSeat) -> [PackageProcedureCommand] {
        beginSandboxActivity(sandbox.seatActivity ?? Self.activity(of: seat)) + [.sit]
    }

    /// The actor walks to the same seat again while the seat is its own
    /// (docs/skyrim/ai/sandbox.md#weights).
    mutating func tryActivitySeatAgain(_ hold: SandboxPlaceHold) -> [PackageProcedureCommand] {
        guard case .sandboxing = state, awaitsSeat, let seat = sandbox.seat else { return [] }
        return switch hold {
        case .gettingUp: []
        case .held: move(to: seat.seat.root)
        case .lost: leaveSandboxSeat() + seekActivities()
        }
    }

    /// Gives the seat back, sat in or only reserved.
    mutating func leaveSandboxSeat() -> [PackageProcedureCommand] {
        guard let seat = sandbox.seat else { return [] }
        let activity = sandbox.seatActivity ?? Self.activity(of: seat)
        sandbox.seat = nil
        sandbox.seatActivity = nil
        return [.endActivity(activity)]
    }

    /// Gives back the seat or the idle marker of a walk that failed.
    mutating func leaveSandboxPlace() -> [PackageProcedureCommand] {
        guard sandbox.marker != nil else { return leaveSandboxSeat() }
        sandbox.marker = nil
        return [.endActivity(.idleMarker)]
    }

    /// A bed is the bed activity, a chair sitting, and a lean or anything else furniture.
    private static func activity(of seat: PackageSeat) -> SandboxActivity {
        switch seat.seat.animationType {
        case FurnitureSeat.sleepAnimation: .sleeping
        case FurnitureSeat.sitAnimation: .sitting
        default: .furniture
        }
    }

    static func isSeatActivity(_ activity: SandboxActivity) -> Bool {
        switch activity {
        case .sitting, .eatSitting, .sleeping, .furniture: true
        case .idleMarker, .eatStanding, .wandering: false
        }
    }
}
