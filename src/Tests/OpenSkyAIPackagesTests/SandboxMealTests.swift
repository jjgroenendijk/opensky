// The life of a sandbox's list of activities, and a meal on a seat.

@testable import OpenSkyAIPackages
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
        #expect(machine.handle(.seated) == [.eat])
        #expect(machine.state == .sandboxing(.eatStanding))
        #expect(machine.sandbox.seat?.furniture == Self.chair)
        #expect(machine.handle(.seated).isEmpty)
        _ = machine.handle(.clock(hours: 10))
        #expect(machine.handle(.clock(hours: 20)).first == .endActivity(.eatSitting))
        #expect(machine.sandbox.seat == nil)
    }

    @Test func withoutFoodTheActorLeavesItsSeatAndWanders() {
        var machine = Self.walkerToAMeal()
        _ = machine.handle(.arrived)
        _ = machine.handle(.seated)
        #expect(machine.handle(.noFood) == [.endActivity(.eatSitting)])
        #expect(machine.state == .sandboxing(.wandering))
        #expect(machine.handle(.noFood).isEmpty)
    }
}
