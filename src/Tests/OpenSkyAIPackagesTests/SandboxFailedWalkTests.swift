// A sandbox whose walk to a seat or a marker fails
// (docs/skyrim/ai/package-schedules.md#a-walk-whose-path-fails).

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyWorldInterface
import Testing

struct SandboxFailedWalkTests {
    private static func machine(eats: Bool) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(kind: .sandbox, center: .zero, radius: 500)
        var sandbox = PackageSandboxSetup(settings: .vanilla, start: .zero)
        sandbox.eats = eats
        sandbox.wanders = false
        setup.sandbox = sandbox
        setup.seed = 7
        return PackageProcedureMachine(setup: setup)
    }

    /// The object has no weight, with every use of it, until the list is built again.
    @Test func aFailedWalkToASeatPicksAnotherActivityAtOnce() {
        let chair = Self.key(0x910)
        let offers = [SandboxOffer.seat(
            furniture: chair, index: 0, animation: FurnitureSeat.sitAnimation, isSpecial: false
        )]
        var machine = Self.machine(eats: true)
        _ = machine.start()
        machine.sandbox.offersSecondsLeft = 5
        machine.sandbox.offers = offers
        machine.sandbox.seat = PackageSeat(
            furniture: chair, index: 0,
            seat: FurnitureSeat(position: .zero, heading: 0, animationType: 1, keyword: nil)
        )
        machine.sandbox.seatActivity = .sitting
        machine.state = .moving
        #expect(machine.handle(.movementFailed)
            == [.endActivity(.sitting), .seekActivities(machine.seatRequest)])
        #expect(machine.sandbox.usedUp == [chair])
        #expect(machine.handle(.activitiesOffered(offers)) == [.eat(.defaultFood)])

        machine.sandbox.offersSecondsLeft = 0
        machine.state = .ready
        _ = machine.handle(.activitiesOffered(offers))
        #expect(machine.sandbox.usedUp.isEmpty, "a new list has all weights again")
    }

    /// A marker that no path leads to is left out of the next pick, also from a new list.
    @Test func aFailedWalkToAMarkerLeavesItOutOfTheNextPick() {
        let marker = Self.key(0x911)
        let offers = [SandboxOffer.idleMarker(marker, position: [100, 0, 0])]
        var machine = Self.machine(eats: false)
        _ = machine.start()
        #expect(machine.handle(.activitiesOffered(offers)) == [.move(to: [100, 0, 0])])
        machine.sandbox.offersSecondsLeft = 0
        #expect(machine.handle(.movementFailed)
            == [.endActivity(.idleMarker), .seekActivities(machine.seatRequest)])
        #expect(machine.handle(.activitiesOffered(offers)).isEmpty)
        #expect(machine.state == .sandboxing(.wandering), "nothing else is there")
    }

    private static func key(_ id: UInt32) -> ReferenceKey {
        .plugin(name: "sandbox.esm", objectID: id)
    }
}
