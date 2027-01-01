// The sandbox procedure: activity lengths from the game settings, timers on the game
// clock, the weighted choice between them, and meals and nights.

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyWorldInterface
import Testing

struct SandboxProcedureTests {
    private static func machine(
        settings: SandboxSettings = .vanilla, eats: Bool = false, sleeps: Bool = false,
        wanders: Bool = true, start: SIMD3<Float> = .zero
    ) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(kind: .sandbox, center: .zero, radius: 500)
        var sandbox = PackageSandboxSetup(settings: settings, start: start)
        sandbox.eats = eats
        sandbox.sleeps = sleeps
        sandbox.wanders = wanders
        setup.sandbox = sandbox
        setup.seed = 7
        return PackageProcedureMachine(setup: setup)
    }

    @Test func anActivityLastsTheBaseTimesItsKindAndEnergy() {
        let settings = SandboxSettings.vanilla
        // 0.2 x 1.5 x (1 + 50 x 0.05 x -0.05) = 0.2625 game hours.
        #expect(abs(settings.baseDuration(of: .idleMarker, energy: 50) - 0.2625) < 0.0001)
        #expect(abs(settings.baseDuration(of: .furniture, energy: 0) - 0.6) < 0.0001)
        let low = settings.duration(of: .idleMarker, energy: 50, unit: 0)
        let high = settings.duration(of: .idleMarker, energy: 50, unit: 1)
        #expect(abs(low - 0.2625 * 0.75) < 0.0001)
        #expect(abs(high - 0.2625 * 1.25) < 0.0001)
    }

    @Test func thePluginSettingsReplaceTheDefaults() throws {
        let file = try GameSettingFixture.plugin(settings: [
            "fSandboxDurationBase": .float(1),
            "fSandboxDurationMultIdleMarker": .float(2),
            "fSandboxEnergyMultIdleMarker": .float(0),
            "fSandboxLunchMin": .float(13),
            "fSandboxMealDurationMax": .float(0.5),
            "fSandboxSleepStartMin": .float(20),
            "fSandboxSleepDurationMax": .float(8),
            "fSandboxCylinderBottom": .float(-40),
            "fSandBoxRadiusHysteresis": .float(10)
        ])
        let settings = SandboxSettings.resolve(store: GameSettingStore(plugins: [("S.esp", file)]))
        #expect(settings.baseDuration(of: .idleMarker, energy: 50) == 2)
        #expect(settings.meals[1].earliest == 13)
        #expect(settings.mealDuration == 0.1 ... 0.5)
        #expect(settings.sleepStart == SandboxMealWindow(earliest: 20, latest: 1))
        #expect(settings.sleepDuration == 6 ... 8)
        #expect(settings.cylinderBottom == -40)
        #expect(settings.radiusHysteresis == 10)
    }

    @Test func anActorOutsideTheAreaWalksInFirst() {
        var outside = Self.machine(start: SIMD3(2000, 0, 0))
        #expect(outside.start().count == 1)
        #expect(outside.state == .moving)
        var inside = Self.machine(start: SIMD3(500, 0, 0))
        let choice = inside.start()
        #expect(choice == [.seekActivities(inside.seatRequest)])
        var below = Self.machine(start: SIMD3(0, 0, -200))
        _ = below.start()
        #expect(below.state == .moving)
    }

    @Test func theActivityEndsWhenItsGameHoursRunOut() {
        var machine = Self.machine(start: SIMD3(5000, 0, 0))
        _ = machine.start()
        #expect(machine.handle(.arrivedAtIdleMarker).isEmpty)
        #expect(machine.state == .sandboxing(.idleMarker))
        let hours = machine.sandbox.hoursLeft
        #expect(hours > 0.2625 * 0.74 && hours < 0.2625 * 1.26)
        #expect(machine.handle(.clock(hours: 10)).isEmpty)
        #expect(machine.handle(.tick(600)).isEmpty)
        #expect(machine.handle(.clock(hours: 10 + Double(hours) / 2)).isEmpty)
        let commands = machine.handle(.clock(hours: 10 + Double(hours) + 0.01))
        #expect(commands.first == .endActivity(.idleMarker))
        #expect(commands.last == .seekActivities(machine.seatRequest))
        #expect(machine.state == .ready)
    }

    @Test func aMarkerGivenWhileWanderingStartsAnIdleMarkerActivity() {
        var machine = Self.wanderer(Self.machine())
        #expect(machine.state == .sandboxing(.wandering))
        #expect(machine.handle(.arrivedAtIdleMarker).isEmpty)
        #expect(machine.state == .sandboxing(.idleMarker))
        #expect(machine.sandbox.hoursLeft > 0.2625 * 0.74)
    }

    /// The way to the area is asked for again after the blocked wait of 0.02 game hours.
    @Test func aFailedWalkToTheAreaIsAskedForAgain() {
        var machine = Self.machine(start: SIMD3(5000, 0, 0))
        let walk = machine.start().last
        #expect(machine.handle(.movementFailed).isEmpty)
        #expect(machine.handle(.clock(hours: 10)).isEmpty)
        #expect(machine.handle(.clock(hours: 10.01)).isEmpty)
        #expect(machine.handle(.clock(hours: 10.03)) == [walk])
        #expect(machine.sandbox.returnsToCentre)
    }

    @Test func anActorPlacedDuringItsBlockedWaitPicksAtOnce() {
        var machine = Self.machine(start: SIMD3(5000, 0, 0))
        _ = machine.start()
        _ = machine.handle(.movementFailed)
        #expect(machine.handle(.placedByGame) == [.seekActivities(machine.seatRequest)])
        #expect(machine.state == .ready)
    }

    @Test func aDueMealCutsTheActivityOnce() {
        var settings = SandboxSettings.vanilla
        settings.meals = [SandboxMealWindow(earliest: 12, latest: 12)]
        settings.mealDuration = 0.5 ... 0.5
        settings.durationBase = 100
        var machine = Self.wanderer(Self.machine(settings: settings, eats: true))
        #expect(machine.handle(.clock(hours: 24 + 11.9)).isEmpty)
        #expect(machine.state == .sandboxing(.wandering))
        let commands = machine.handle(.clock(hours: 24 + 12.1))
        #expect(commands == [.endActivity(.wandering), .seekActivities(machine.seatRequest)])
        #expect(machine.sandbox.meals == [SandboxSlot(start: 36, end: 36.5)])
        // With a chair, eating on it weighs 100,000 against 100 and 1.
        let candidates = machine.sandboxCandidates([Self.chairOffer])
        #expect(candidates.map(\.activity) == [.sitting, .eatSitting, .eatStanding, .wandering])
        #expect(machine.candidateWeights(candidates) == [1, 100_000, 100, 1])
        // Without one the counters decide, and the meal does not cut the next activity.
        #expect(machine.candidateWeights(machine.sandboxCandidates([])) == [128, 128])
        _ = machine.handle(.activitiesOffered([]))
        _ = machine.beginSandboxActivity(.wandering)
        #expect(machine.handle(.clock(hours: 24 + 12.2)).isEmpty)
    }

    @Test func anActorThatMayNotEatSkipsTheMeal() {
        var settings = SandboxSettings.vanilla
        settings.meals = [SandboxMealWindow(earliest: 12, latest: 12)]
        var machine = Self.wanderer(Self.machine(settings: settings))
        _ = machine.handle(.clock(hours: 12.05))
        #expect(machine.state == .sandboxing(.wandering))
        #expect(machine.mealSlot == nil)
    }

    @Test func aNightSendsTheActorToBedUntilItEnds() {
        var settings = SandboxSettings.vanilla
        settings.sleepStart = SandboxMealWindow(earliest: 25, latest: 25)
        settings.sleepDuration = 6 ... 6
        var machine = Self.machine(settings: settings, sleeps: true)
        _ = machine.start()
        // The night of day 0 started at 25:00, so it is on at 02:00 of day 1.
        #expect(machine.handle(.clock(hours: 26)).isEmpty)
        #expect(machine.nightSlot == SandboxSlot(start: 25, end: 31))
        let candidates = machine.sandboxCandidates([Self.bedOffer, Self.chairOffer])
        #expect(candidates.map(\.activity) == [.sleeping, .sitting, .wandering])
        #expect(machine.candidateWeights(candidates) == [100_000, 1, 1])
        machine.sandbox.seat = PackageSeat(furniture: Self.bed, index: 0, seat: Self.seat(2))
        machine.sandbox.seatActivity = .sleeping
        _ = machine.beginSandboxActivity(.sleeping)
        #expect(machine.awaitsSeat)
        #expect(machine.handle(.seated).isEmpty)
        #expect(machine.handle(.clock(hours: 30)).isEmpty, "a sleeper stays in bed at night")
        #expect(machine.state == .sandboxing(.sleeping))
        #expect(!machine.awaitsSeat, "it lies in the bed already")
        #expect(machine.handle(.clock(hours: 32)).first == .endActivity(.sleeping))
    }

    /// An entry that hung ends no activity: the actor walks to the same seat again.
    @Test(arguments: [SandboxPlaceHold.held, .gettingUp, .lost])
    func aSeatWhoseEntryHungIsTriedAgain(hold: SandboxPlaceHold) {
        var machine = Self.machine(settings: .vanilla)
        _ = machine.start()
        let seat = PackageSeat(furniture: Self.bed, index: 0, seat: Self.seat(1))
        machine.sandbox.seat = seat
        machine.sandbox.seatActivity = .sitting
        _ = machine.beginSandboxActivity(.sitting)
        let commands = machine.handle(.seatLeft(hold))
        switch hold {
        case .held:
            #expect(commands == [.move(to: seat.seat.root)])
            #expect(machine.sandbox.seat == seat)
            #expect(machine.handle(.arrived) == [.sit])
        case .gettingUp:
            #expect(commands.isEmpty)
        case .lost:
            #expect(commands.first == .endActivity(.sitting))
            #expect(machine.sandbox.seat == nil)
        }
        _ = machine.handle(.seated)
        #expect(hold == .lost || machine.handle(.seatLeft(.held)).isEmpty, "it sits now")
    }

    @Test func theKindJustPickedIsRareAndTheOthersGrow() {
        var weights = SandboxWeights()
        #expect(weights[.sitting] == 128)
        weights.picked(.sitting)
        #expect(weights[.sitting] == 1)
        #expect(weights[.wandering] == 129)
        for _ in 0 ..< 200 {
            weights.picked(.sitting)
        }
        #expect(weights[.wandering] == 255)
    }

    @Test func eachSeatIsACandidateButNotTheOneJustUsed() {
        var machine = Self.machine(eats: true)
        machine.sandbox.lastSeat = SandboxSeatPlace(furniture: Self.chair, index: 0)
        machine.sandbox.lastActivity = .sitting
        let second = SandboxOffer.seat(
            furniture: Self.chair, index: 1, animation: 1, isSpecial: false
        )
        #expect(
            machine.sandboxCandidates([Self.chairOffer, second]).map(\.activity)
                == [.eatSitting, .sitting, .eatSitting, .eatStanding, .wandering]
        )
        machine.sandbox.lastActivity = .wandering
        #expect(
            machine.sandboxCandidates([Self.chairOffer]).map(\.activity)
                == [.eatStanding, .wandering]
        )
    }

    @Test func aSandboxWalksToItsSeatSitsAndThenChoosesAgain() {
        var machine = Self.machine(wanders: false)
        _ = machine.start()
        #expect(machine.seatRequest.radius == 500)
        #expect(
            machine.handle(.activitiesOffered([Self.chairOffer]))
                == [.reserveSeat(furniture: Self.chair, index: 0)]
        )
        let chair = Self.seat(1)
        let seat = PackageSeat(furniture: Self.chair, index: 0, seat: chair)
        #expect(machine.handle(.seatOffered(seat)) == [.move(to: chair.root)])
        #expect(machine.handle(.arrived) == [.sit])
        #expect(machine.state == .sandboxing(.sitting))
        _ = machine.handle(.clock(hours: 100))
        #expect(machine.handle(.clock(hours: 200)).isEmpty, "the time starts on the seat")
        #expect(machine.handle(.seated).isEmpty)
        let standing = machine.handle(.clock(hours: 300))
        #expect(standing == [.endActivity(.sitting), .seekActivities(machine.seatRequest)])
        #expect(machine.sandbox.seat == nil)
    }

    @MainActor @Test func aSandboxWalksToThePickedIdleMarker() {
        var machine = Self.machine(wanders: false)
        _ = machine.start()
        #expect(!machine.idleArea(defaults: .vanilla).allowsMarkers)
        let marker = ReferenceKey.plugin(name: "seat.esm", objectID: 12)
        let offer = SandboxOffer.idleMarker(marker, position: [50, 0, 0])
        #expect(machine.handle(.activitiesOffered([offer])) == [.move(to: [50, 0, 0])])
        #expect(machine.idleArea(defaults: .vanilla).wanted == marker)
        #expect(machine.handle(.arrivedAtIdleMarker).isEmpty)
        #expect(machine.state == .sandboxing(.idleMarker))
    }

    @Test func aTakenSeatOrAnEmptyAreaMakesTheActorWander() {
        var machine = Self.machine()
        _ = machine.start()
        #expect(machine.handle(.activitiesOffered([])).count == 1)
        #expect(machine.state == .moving)
        var late = Self.machine()
        _ = late.start()
        #expect(late.handle(.seatOffered(nil)).count == 1)
        #expect(late.state == .moving)
    }

    @MainActor @Test func aRadiusOfZeroSearchesSixThousandUnits() {
        let machine = PackageProcedureMachine(
            setup: PackageProcedureSetup(kind: .sandbox, center: .zero, radius: 0)
        )
        #expect(machine.seatRequest.radius == 6000)
        #expect(machine.idleArea(defaults: .vanilla).radius == 6000)
    }
}

extension SandboxProcedureTests {
    private static let chair = ReferenceKey.plugin(name: "seat.esm", objectID: 10)
    private static let bed = ReferenceKey.plugin(name: "seat.esm", objectID: 11)
    private static let chairOffer = SandboxOffer.seat(
        furniture: chair, index: 0, animation: 1, isSpecial: false
    )
    private static let bedOffer = SandboxOffer.seat(
        furniture: bed, index: 0, animation: 2, isSpecial: false
    )

    private static func seat(_ animation: UInt16) -> FurnitureSeat {
        FurnitureSeat(
            position: [100, 0, 0], heading: 0, animationType: animation, keyword: nil
        )
    }

    /// The machine after its first choice was to wander and it arrived.
    private static func wanderer(_ machine: PackageProcedureMachine) -> PackageProcedureMachine {
        var machine = machine
        _ = machine.start()
        _ = machine.beginSandboxActivity(.wandering)
        return machine
    }
}
