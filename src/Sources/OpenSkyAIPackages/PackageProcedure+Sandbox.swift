// The sandbox procedure: one timed activity after another inside the package's area,
// with meals at the game's meal times and sleep at night. Creation Kit wiki "Sandbox (Procedure)";
// docs/skyrim/ai/sandbox.md.

import OpenSkyConditions
import OpenSkyFormatsESM
public import OpenSkyWorldInterface
import simd

/// What a sandbox reads from its parameters and from the game settings.
nonisolated public struct PackageSandboxSetup: Equatable, Sendable {
    public var settings: SandboxSettings
    /// The Energy parameter, 0 to 100. A lively actor wanders longer and sits less.
    var energy: Float = 50
    /// The Energy of the actor's record, which sets the waits between its wander walks.
    var ownEnergy: Float = 50
    var eats = false
    public var usesIdleMarkers = true
    /// Allow Wandering.
    var wanders = true
    /// Allow Sitting, Allow Sleeping, and Allow Special Furniture.
    var sits = true
    var sleeps = false
    var usesSpecialFurniture = false
    /// Allow Conversation: the running package takes random conversations.
    public var allowsConversation = true
    /// Where the actor stood when the procedure started.
    var start: SIMD3<Float>
}

/// One meal or one night's sleep, in game hours since the calendar's start.
nonisolated struct SandboxSlot: Equatable, Sendable {
    let start: Double
    let end: Double

    func contains(_ hours: Double) -> Bool {
        hours >= start && hours < end
    }
}

nonisolated struct SandboxProgress: Equatable, Sendable {
    /// The rolled length of the current activity.
    var length: Float = 0
    /// The activity the actor goes back to, after it got up outside its place.
    var goesBack: SandboxReturn?
    /// The last walk failed, so the actor stays where it is for one activity.
    var walkFailed = false
    /// The clock at the last `clock` event, in game hours.
    var hours: Double?
    /// Game hours until the current activity ends.
    var hoursLeft: Float = 0
    /// The hours count: a seat's activity waits until the actor sits or lies.
    var clockRuns = true
    /// The idle of the meal has played.
    var eats = false
    /// The meals of day `slotDay`, rolled once per day as the wiki describes.
    var meals: [SandboxSlot] = []
    /// Last night and tonight: last night's slot can still be on in the morning.
    var nights: [SandboxSlot] = []
    var slotDay: Int?
    /// The start of the last slot that made the actor choose.
    var servedSlot: Double?
    /// The seat the actor walks to or sits in, and what it does there.
    var seat: PackageSeat?
    var seatActivity: SandboxActivity?
    /// The idle marker the actor walks to or uses.
    var marker: ReferenceKey?
    var markerPoint: SIMD3<Float>?
    /// The Wandering activity that runs now, also during its walks.
    var wander: SandboxWander?
    /// Where the actor stood at the last `clock` event.
    var feet: SIMD3<Float>?
    /// The actor walks to the centre, because it is outside the place.
    var returnsToCentre = false
    var weights = SandboxWeights()
    /// The list of the last pick that built one, and the real seconds it may still serve.
    var offers: [SandboxOffer] = []
    var offersSecondsLeft: Float = 0
    /// The meals of this list that failed for want of food.
    var failedMeals: [SandboxCandidate] = []
    /// The objects of this list that have no weight, with every use of each: the actor left
    /// one, or found no path to it (docs/skyrim/ai/sandbox.md#weights).
    var usedUp: Set<ReferenceKey> = []
    /// The object whose walk failed just now, which the next pick leaves out.
    var unreached: ReferenceKey?
    /// The seat of the last choice, which the next one leaves out.
    var lastSeat: SandboxSeatPlace?
    var lastActivity: SandboxActivity?
    /// The activity of a save, until the actor does it again.
    var resumes: SandboxResumption?
    /// A save gave this progress, and the actor did not go on yet.
    var isRestored = false
}

nonisolated extension PackageProcedureMachine {
    private static let hoursPerDay: Double = 24

    var sandboxSetup: PackageSandboxSetup {
        setup.sandbox ?? PackageSandboxSetup(settings: .vanilla, start: center)
    }

    /// An actor already inside the area chooses at once; one outside walks in first.
    mutating func startSandbox() -> [PackageProcedureCommand] {
        guard isInPlace(sandboxSetup.start) else {
            return chainCommands + returnToCentre()
        }
        return chainCommands + seekActivities()
    }

    /// The idle runtime gave the actor a marker, at the end of a walk or while it wandered.
    mutating func handleArrivalAtIdleMarker() -> [PackageProcedureCommand] {
        if state == .sandboxing(.wandering) {
            return beginSandboxActivity(.idleMarker)
        }
        guard state == .moving else { return [] }
        return kind == .sandbox ? beginSandboxActivity(.idleMarker) : handleArrival()
    }

    /// Starts `activity` and rolls how long it lasts.
    mutating func beginSandboxActivity(_ activity: SandboxActivity) -> [PackageProcedureCommand] {
        sandbox.lastActivity = activity
        sandbox.returnsToCentre = false
        sandbox.clockRuns = !Self.isSeatActivity(activity)
        sandbox.eats = false
        let sandboxSetup = sandboxSetup
        let same = sandbox.goesBack.flatMap { $0.activity == activity ? $0.length : nil }
        sandbox.goesBack = nil
        let resumed = sandbox.resumes.flatMap { $0.activity == activity ? $0 : nil }
        // A meal on a seat gets its hours when the actor sits.
        if activity != .eatSitting {
            sandbox.resumes = nil
        }
        sandbox.length = same ?? resumed?.length ?? sandboxSetup.settings.duration(
            of: activity, energy: sandboxSetup.energy, unit: randomUnit()
        )
        sandbox.hoursLeft = resumed?.hoursLeft ?? sandbox.length
        sandbox.wander = nil
        if activity == .wandering {
            noteWandering()
        }
        state = .sandboxing(activity)
        return activity == .eatStanding ? [.eat(.defaultFood)] : []
    }

    /// The actor walks into its seat or bed, and the activity's time does not run yet.
    var awaitsSeat: Bool {
        if case .sandboxing = state {
            return !sandbox.clockRuns
        }
        return state == .sittingDown
    }

    /// The actor sits or lies, so the activity's time starts. A meal starts on this seat with
    /// a time of its own. The seat keeps its activity, which gives it back.
    mutating func handleSeated() -> [PackageProcedureCommand] {
        guard awaitsSeat else { return [] }
        if state == .sittingDown {
            return countFurnitureUse()
        }
        guard state == .sandboxing(.eatSitting) else {
            sandbox.clockRuns = true
            return []
        }
        let commands = beginSandboxActivity(.eatStanding)
        sandbox.lastActivity = .eatSitting
        return commands
    }

    /// Without food the meal fails: its entry has no weight in this list, and the actor
    /// picks another activity at once. An Eat procedure fails.
    mutating func handleNoFood() -> [PackageProcedureCommand] {
        if state == .eating {
            return failToEat()
        }
        guard state == .sandboxing(.eatStanding) else { return [] }
        let place = sandbox.seat.map {
            SandboxSeatPlace(furniture: $0.furniture, index: $0.index)
        }
        sandbox.failedMeals.append(SandboxCandidate(
            activity: place == nil ? .eatStanding : .eatSitting, seat: place
        ))
        return leaveSandboxSeat() + seekActivities()
    }

    /// The game placed the actor, as during a wait: it picks from a new list.
    mutating func handleForcedPick() -> [PackageProcedureCommand] {
        guard kind == .sandbox else { return [] }
        sandbox.offersSecondsLeft = 0
        switch state {
        case let .sandboxing(activity):
            return endSandboxActivity(activity) + seekActivities()
        case .moving:
            return leaveSandboxPlace() + [.stop] + seekActivities()
        case .blocked:
            return seekActivities()
        default:
            return []
        }
    }

    /// Counts the activity down in game hours. A meal or a night that starts cuts it short.
    mutating func handleClock(
        _ hours: Double, feet: SIMD3<Float>?
    ) -> [PackageProcedureCommand] {
        if kind == .wander, isBlocked {
            return wanderAfterFailedWalk(feet: feet)
        }
        guard kind == .sandbox, !isBlocked else { return walkAfterBlockedWait(at: hours) }
        sandbox.feet = feet ?? sandbox.feet
        let elapsed = sandbox.hours.map { max(0, hours - $0) } ?? 0
        sandbox.hours = hours
        rollSlots(day: Int(floor(hours / Self.hoursPerDay)))
        if let commands = leavePlaceWhenOutside() {
            return commands
        }
        guard let activity = runningActivity else { return [] }
        if sandbox.clockRuns {
            sandbox.hoursLeft -= Float(elapsed)
        }
        let isCut = newSlotCuts(activity)
        guard sandbox.clockRuns && sandbox.hoursLeft <= 0 || isCut else { return [] }
        if activity == .sleeping, nightSlot != nil, !isCut {
            let commands = beginSandboxActivity(.sleeping)
            sandbox.clockRuns = true
            return commands
        }
        useUpPlace()
        let stop: [PackageProcedureCommand] = state == .moving ? [.stop] : []
        return stop + endSandboxActivity(activity) + moveAlongChain() + seekActivities()
    }

    /// The activity whose time counts now.
    var runningActivity: SandboxActivity? {
        if case let .sandboxing(activity) = state {
            return activity
        }
        return walksWhileWandering ? .wandering : nil
    }

    mutating func endSandboxActivity(
        _ activity: SandboxActivity
    ) -> [PackageProcedureCommand] {
        sandbox.marker = nil
        return sandbox.seat == nil ? [.endActivity(activity)] : leaveSandboxSeat()
    }

    /// Today's meal that is on now, when the package lets the actor eat.
    var mealSlot: SandboxSlot? {
        slot(in: sandbox.meals, allowed: sandboxSetup.eats)
    }

    /// The night that is on now, when the package lets the actor sleep.
    var nightSlot: SandboxSlot? {
        slot(in: sandbox.nights, allowed: sandboxSetup.sleeps)
    }

    private func slot(in slots: [SandboxSlot], allowed: Bool) -> SandboxSlot? {
        guard allowed, let now = sandbox.hours else { return nil }
        return slots.first { $0.contains(now) }
    }

    /// Each slot cuts one activity: an actor that finds no bed or chair goes on after that.
    private func newSlotCuts(_ activity: SandboxActivity) -> Bool {
        if let mealSlot {
            return mealSlot.start != sandbox.servedSlot
                && activity != .eatStanding && activity != .eatSitting
        }
        guard let nightSlot else { return false }
        return nightSlot.start != sandbox.servedSlot && activity != .sleeping
    }

    private mutating func rollSlots(day: Int) {
        guard sandbox.slotDay != day else { return }
        let settings = sandboxSetup.settings
        let known = sandbox.slotDay == day - 1 ? sandbox.nights.last : nil
        let lastNight = known
            ?? rollSlot(day: day - 1, window: settings.sleepStart, lasts: settings.sleepDuration)
        sandbox.slotDay = day
        sandbox.meals = settings.meals.map {
            rollSlot(day: day, window: $0, lasts: settings.mealDuration)
        }
        let tonight = rollSlot(
            day: day, window: settings.sleepStart, lasts: settings.sleepDuration
        )
        sandbox.nights = [lastNight, tonight]
    }

    private mutating func rollSlot(
        day: Int, window: SandboxMealWindow, lasts: ClosedRange<Float>
    ) -> SandboxSlot {
        let overnight = window.latest < window.earliest ? Float(Self.hoursPerDay) : 0
        let hour = window.earliest
            + (window.latest + overnight - window.earliest) * randomUnit()
        let length = lasts.lowerBound + (lasts.upperBound - lasts.lowerBound) * randomUnit()
        let start = Double(day) * Self.hoursPerDay + Double(hour)
        return SandboxSlot(start: start, end: start + Double(length))
    }

    mutating func randomUnit() -> Float {
        Float(random.next() & 0xFFFF) / Float(UInt16.max)
    }
}
