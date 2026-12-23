// A sandboxing actor whose centre moved away goes back to the seat or marker it used
// (docs/skyrim/ai/sandbox.md#a-centre-that-moves).

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

struct SandboxReturnTests {
    private static let marker = ReferenceKey.plugin(name: "seat.esm", objectID: 12)
    private static let seat = PackageSeat(
        furniture: .plugin(name: "seat.esm", objectID: 10), index: 0,
        seat: FurnitureSeat(position: [400, 0, 0], heading: 0, animationType: 1, keyword: nil)
    )
    private static let reserve = PackageProcedureCommand.reserveSeat(
        furniture: seat.furniture, index: 0
    )

    private static func machine() -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(kind: .sandbox, center: .zero, radius: 500)
        setup.sandbox = PackageSandboxSetup(settings: .vanilla, start: .zero)
        setup.seed = 7
        var machine = PackageProcedureMachine(setup: setup)
        _ = machine.start()
        return machine
    }

    /// Sits on the seat for 0.4 hours, and then the centre moves `shift` units away from it.
    private static func leftBehind(by shift: Float) -> PackageProcedureMachine {
        var machine = machine()
        machine.sandbox.seat = seat
        machine.sandbox.seatActivity = .sitting
        _ = machine.beginSandboxActivity(.sitting)
        _ = machine.handle(.seated)
        machine.sandbox.length = 0.4
        _ = machine.handle(.placed([400 - 500 - shift, 0, 0], actor: seat.seat.root))
        return machine
    }

    @Test func anActorGetsUpAndGoesStraightBackToItsSeat() {
        var machine = Self.leftBehind(by: 40)
        #expect(machine.state == .leavingPlace)
        #expect(machine.placeLeft == .seat(Self.seat))
        #expect(machine.handle(.placeLeft(.gettingUp)).isEmpty)
        #expect(machine.handle(.placeLeft(.held)) == [Self.reserve])
        #expect(machine.handle(.seatOffered(Self.seat)) == [.move(to: Self.seat.seat.root)])
        #expect(machine.handle(.arrived) == [.sit])
        #expect(machine.state == .sandboxing(.sitting))
        #expect(machine.sandbox.hoursLeft == 0.4, "the clock is new, the length is the same")
        #expect(machine.awaitsSeat)
        // The seat is still outside, so the actor gets up again.
        _ = machine.handle(.seated)
        let commands = machine.handle(.clock(hours: 10, feet: Self.seat.seat.root))
        #expect(commands == [.endActivity(.sitting)])
        #expect(machine.state == .leavingPlace)
    }

    @Test func aTakenSeatMakesTheActorPickAtOnce() {
        var lost = Self.leftBehind(by: 40)
        #expect(lost.handle(.placeLeft(.lost)) == [.stop, .seekActivities(lost.seatRequest)])
        #expect(!lost.seatRequest.isRetest, "it is a new list")
        #expect(lost.sandbox.lastSeat == nil, "the old seat may be picked again")
        var late = Self.leftBehind(by: 40)
        _ = late.handle(.placeLeft(.held))
        #expect(late.handle(.seatOffered(nil)) == [.stop, .seekActivities(late.seatRequest)])
    }

    @Test func aSeatTooFarOutTradesItsPathWithTheCentre() {
        var machine = Self.leftBehind(by: 60)
        let centre = machine.center
        #expect(machine.handle(.placeLeft(.held)) == [.move(to: centre)])
        #expect(machine.handle(.placeLeft(.held)) == [.move(to: Self.seat.seat.root)])
        #expect(machine.handle(.placeLeft(.held)) == [.move(to: centre)])
        #expect(machine.handle(.placeLeft(.lost)).last == .seekActivities(machine.seatRequest))
    }

    @Test func aSeatInsideOrAMealKeepsItsActor() {
        #expect(Self.leftBehind(by: -10).state == .sandboxing(.sitting))
        var eater = Self.machine()
        eater.sandbox.seat = Self.seat
        eater.state = .sandboxing(.eatStanding)
        #expect(eater.handle(.placed([5000, 0, 0], actor: .zero)).isEmpty)
        #expect(eater.state == .sandboxing(.eatStanding))
    }

    @Test func anIdleMarkerIsGoneBackToAsWell() {
        var machine = Self.machine()
        _ = machine.handle(.activitiesOffered([.idleMarker(Self.marker, position: [400, 0, 0])]))
        machine.sandbox.marker = Self.marker
        machine.sandbox.markerPoint = [400, 0, 0]
        _ = machine.beginSandboxActivity(.idleMarker)
        #expect(machine.handle(.placed([-140, 0, 0], actor: [400, 0, 0]))
            == [.endActivity(.idleMarker)])
        #expect(machine.placeLeft == .idleMarker(Self.marker, at: [400, 0, 0]))
        #expect(machine.handle(.placeLeft(.held)) == [.move(to: [400, 0, 0])])
        #expect(machine.sandbox.marker == Self.marker)
    }

    /// Without a place of its own the actor picks, and wandering then walks to the centre.
    @Test func aWandererOutsidePicksAgainAndWalksIn() {
        var machine = Self.machine()
        _ = machine.beginSandboxActivity(.wandering)
        #expect(machine.handle(.placed([2000, 0, 0], actor: .zero))
            == [.endActivity(.wandering), .seekActivities(machine.seatRequest)])
        #expect(machine.handle(.activitiesOffered([])) == [.move(to: [2000, 0, 0])])
        #expect(machine.sandbox.returnsToCentre)
        // A walk that fails gives one activity where the actor stands.
        _ = machine.handle(.movementFailed)
        #expect(machine.state == .sandboxing(.wandering))
        #expect(machine.handle(.clock(hours: 10, feet: .zero)).isEmpty)
    }
}
