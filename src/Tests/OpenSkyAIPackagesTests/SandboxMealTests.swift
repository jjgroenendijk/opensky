// The life of a sandbox's list of activities, and a meal on a seat.

@testable import OpenSkyAIPackages
import OpenSkyConditions
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

struct SandboxMealTests {
    private static let marker = ReferenceKey.plugin(name: "seat.esm", objectID: 12)
    private static let other = ReferenceKey.plugin(name: "seat.esm", objectID: 13)
    private static let chair = ReferenceKey.plugin(name: "seat.esm", objectID: 10)
    private static let markerOffer = SandboxOffer.idleMarker(marker, position: [50, 0, 0])
    private static let otherOffer = SandboxOffer.idleMarker(other, position: [90, 0, 0])

    /// It cannot wander, so its list holds only what the world offers.
    private static func machine(eats: Bool = false) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(kind: .sandbox, center: .zero, radius: 500)
        var sandbox = PackageSandboxSetup(settings: .vanilla, start: .zero)
        sandbox.wanders = false
        sandbox.eats = eats
        setup.sandbox = sandbox
        var machine = PackageProcedureMachine(setup: setup)
        _ = machine.start()
        return machine
    }

    @Test func aPickInsideTheLifeUsesTheOldListAgain() {
        var machine = Self.machine()
        _ = machine.handle(.activitiesOffered([Self.markerOffer]))
        #expect((3 ... 6).contains(machine.sandbox.offersSecondsLeft))
        _ = machine.seekActivities()
        _ = machine.handle(.tick(2.9))
        // The new marker is not on the old list, and the old one is still free.
        #expect(machine.handle(.activitiesOffered([Self.otherOffer, Self.markerOffer]))
            == [.move(to: [50, 0, 0])])
        _ = machine.seekActivities()
        #expect(machine.handle(.activitiesOffered([Self.otherOffer])).isEmpty)
        #expect(machine.state == .sandboxing(.wandering), "nothing of the old list is free")
        _ = machine.seekActivities()
        _ = machine.handle(.tick(3.2))
        #expect(machine.handle(.activitiesOffered([Self.otherOffer]))
            == [.move(to: [90, 0, 0])])
    }

    @Test func aTakenSeatEndsTheLifeOfTheList() {
        var machine = Self.machine()
        _ = machine.handle(.activitiesOffered([Self.markerOffer]))
        _ = machine.seekActivities()
        _ = machine.handle(.seatOffered(nil))
        #expect(machine.sandbox.offersSecondsLeft == 0)
    }

    private static func walkerToAMeal() -> PackageProcedureMachine {
        var machine = Self.machine(eats: true)
        machine.sandbox.seatActivity = .eatSitting
        let seat = FurnitureSeat(
            position: [100, 0, 0], heading: 0, animationType: 1, keyword: nil
        )
        _ = machine.handle(.seatOffered(PackageSeat(furniture: chair, index: 0, seat: seat)))
        return machine
    }

    @Test func theMealStartsOnceTheActorSits() {
        var machine = Self.walkerToAMeal()
        #expect(machine.handle(.arrived) == [.sit])
        #expect(machine.state == .sandboxing(.eatSitting))
        #expect(machine.handle(.seated) == [.eat(.defaultFood)])
        #expect(machine.state == .sandboxing(.eatStanding))
        #expect(machine.sandbox.seat?.furniture == Self.chair)
        #expect(machine.handle(.seated).isEmpty)
        _ = machine.handle(.clock(hours: 10))
        #expect(machine.handle(.clock(hours: 20)).first == .endActivity(.eatSitting))
        #expect(machine.sandbox.seat == nil)
    }

    @Test func withoutFoodTheActorPicksAnotherActivityAtOnce() {
        var machine = Self.walkerToAMeal()
        _ = machine.handle(.arrived)
        _ = machine.handle(.seated)
        let commands = machine.handle(.noFood)
        #expect(commands == [.endActivity(.eatSitting), .seekActivities(machine.seatRequest)])
        #expect(machine.state == .ready)
        #expect(machine.handle(.noFood).isEmpty)
    }

    /// The list holds a meal and a marker, so after a failed meal only the marker is left.
    @Test func aFailedMealHasNoWeightUntilANewList() {
        for seed in UInt64(1) ... 20 {
            var machine = Self.machine(eats: true)
            machine.random = ConditionRandom(seed: seed)
            machine.sandbox.offers = [Self.markerOffer]
            machine.sandbox.offersSecondsLeft = 3
            _ = machine.beginSandboxActivity(.eatStanding)
            _ = machine.handle(.noFood)
            #expect(machine.handle(.activitiesOffered([Self.markerOffer]))
                == [.move(to: [50, 0, 0])])
            _ = machine.seekActivities()
            _ = machine.handle(.tick(3.1))
            _ = machine.handle(.activitiesOffered([Self.markerOffer]))
            #expect(machine.sandbox.failedMeals.isEmpty)
        }
    }

    @Test func anEaterAsksAtEachUpdateUntilAnIdlePlays() {
        var machine = Self.machine(eats: true)
        #expect(machine.beginSandboxActivity(.eatStanding) == [.eat(.defaultFood)])
        #expect(machine.handle(.tick(0.1)) == [.eat(.defaultFood)])
        #expect(machine.handle(.tick(0.1)) == [.eat(.defaultFood)])
        #expect(machine.handle(.eats).isEmpty)
        #expect(machine.handle(.tick(0.1)).isEmpty)
    }

    /// The old list finds its marker at its present place, and tests it in 3D without height.
    @Test func aPickInsideTheLifeUsesThePresentPlace() {
        var machine = Self.machine()
        #expect(!machine.seatRequest.isRetest)
        _ = machine.handle(.activitiesOffered([Self.markerOffer]))
        #expect(machine.seatRequest.isRetest)
        _ = machine.seekActivities()
        let moved = SandboxOffer.idleMarker(Self.marker, position: [70, 0, 0])
        #expect(machine.handle(.activitiesOffered([moved])) == [.move(to: [70, 0, 0])])
    }

    @Test func aRetestMeasuresIn3DAndIgnoresTheHeight() {
        var request = SandboxSeatRequest(
            center: .zero, radius: 500, height: -100 ... 150,
            sits: true, sleeps: false, usesSpecialFurniture: false
        )
        let high = FurnitureSeat(
            position: [0, 0, 300], heading: 0, animationType: 1, keyword: nil
        )
        let corner = FurnitureSeat(
            position: [490, 0, 120], heading: 0, animationType: 1, keyword: nil
        )
        #expect(!request.admits(high, isSpecial: false))
        #expect(request.admits(corner, isSpecial: false))
        request.isRetest = true
        #expect(request.admits(high, isSpecial: false))
        #expect(!request.admits(corner, isSpecial: false))
    }

    @Test func aPlacementByTheGameForcesANewPickWithANewList() {
        var machine = Self.machine()
        _ = machine.handle(.activitiesOffered([Self.markerOffer]))
        _ = machine.handle(.arrivedAtIdleMarker)
        let commands = machine.handle(.placedByGame)
        #expect(commands == [
            .endActivity(.idleMarker), .seekActivities(machine.seatRequest)
        ])
        #expect(machine.handle(.activitiesOffered([Self.otherOffer]))
            == [.move(to: [90, 0, 0])])
        // A walk to a marker gives the marker back.
        let onTheWay = machine.handle(.placedByGame)
        #expect(onTheWay == [
            .endActivity(.idleMarker), .stop, .seekActivities(machine.seatRequest)
        ])
    }
}
