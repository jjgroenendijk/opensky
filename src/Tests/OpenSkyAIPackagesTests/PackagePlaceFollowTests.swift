// The place of a running procedure follows its reference, and a sandbox's centre moves on
// along the chain of links (docs/skyrim/ai/sandbox.md).

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct PackagePlaceFollowTests {
    private static let first = PackagePlaceReference(
        key: .plugin(name: "base.esm", objectID: 0x30), kind: .other
    )
    private static let second = PackagePlaceReference(
        key: .plugin(name: "base.esm", objectID: 0x31), kind: .marker
    )

    private static func travel(to kind: PackagePlaceReference.Kind) -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(kind: .travel, center: .zero, destination: .zero)
        setup.placeReference = PackagePlaceReference(key: first.key, kind: kind)
        var machine = PackageProcedureMachine(setup: setup)
        _ = machine.start()
        return machine
    }

    /// A sandbox of 500 units round the origin, with the actor at its centre.
    private static func sandbox() -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(kind: .sandbox, center: .zero, radius: 500)
        setup.sandbox = PackageSandboxSetup(settings: .vanilla, start: .zero)
        setup.placeReference = first
        return PackageProcedureMachine(setup: setup)
    }

    @Test(arguments: [
        (PackagePlaceReference.Kind.other, Float(300)), (.actor, 100)
    ])
    func aTravelAsksForANewPathPastItsLimit(kind: PackagePlaceReference.Kind, limit: Float) {
        var machine = Self.travel(to: kind)
        let near = SIMD3<Float>(limit, 0, 0)
        #expect(machine.needsPlace(near))
        #expect(machine.handle(.placed(near, actor: .zero)).isEmpty)
        #expect(!machine.needsPlace(near))
        // The distance counts from the goal of the present path.
        let far = SIMD3<Float>(limit + 1, 0, 0)
        let commands = machine.handle(.placed(far, actor: .zero))
        #expect(commands == [.move(to: far)])
        #expect(machine.goal == far)
    }

    @Test func aSandboxMeasuresFromTheNewCentreAtOnce() {
        var machine = Self.sandbox()
        _ = machine.start()
        _ = machine.handle(.activitiesOffered([]))
        _ = machine.handle(.arrived)
        #expect(machine.state == .sandboxing(.wandering))

        #expect(machine.handle(.placed([500, 0, 0], actor: .zero)).isEmpty)
        #expect(machine.seatRequest.center == [500, 0, 0])
        let commands = machine.handle(.placed([2000, 0, 0], actor: .zero))
        #expect(commands == [.endActivity(.wandering), .seekActivities(machine.seatRequest)])
        #expect(machine.handle(.activitiesOffered([])) == [.move(to: [2000, 0, 0])])
        // The walk goes on while its goal stays inside, and ends at the area's edge.
        #expect(machine.handle(.placed([2010, 0, 0], actor: .zero)).isEmpty)
        #expect(!machine.hasReachedArea([1500, 0, 0]))
        #expect(machine.hasReachedArea([1520, 0, 0]))
        #expect(machine.handle(.arrived) == [.stop])
        #expect(machine.state == .sandboxing(.wandering))
        #expect(!machine.hasReachedArea([1520, 0, 0]), "only the walk back ends early")
    }

    /// A walk is replaced only when its goal is outside the radius plus the hysteresis.
    @Test func aWalkWhoseGoalLeftTheSandboxIsReplaced() {
        var machine = Self.sandbox()
        _ = machine.start()
        _ = machine.handle(.activitiesOffered([]))
        machine.state = .moving
        machine.lastGoal = .zero
        #expect(machine.handle(.placed([550, 0, 0], actor: [5000, 0, 0])).isEmpty)
        #expect(machine.handle(.placed([551, 0, 0], actor: [551, 0, 0]))
            == [.move(to: [551, 0, 0])])
    }

    /// A sitting actor counts at its seat, so furniture still inside keeps its user.
    @Test func aSeatedActorCountsAtItsSeat() {
        var machine = Self.sandbox()
        let seat = PackageSeat(
            furniture: .plugin(name: "base.esm", objectID: 0x40), index: 0,
            seat: FurnitureSeat(
                position: [500, 0, 0], heading: 0,
                animationType: FurnitureSeat.sitAnimation, keyword: nil
            )
        )
        machine.sandbox.seat = seat
        machine.state = .sandboxing(.sitting)
        #expect(machine.handle(.placed([900, 0, 0], actor: .zero)).isEmpty)
        #expect(machine.handle(.placed([2000, 0, 0], actor: .zero))
            == [.endActivity(.sitting)])
    }

    /// A linked reference that is missing or gone fails the procedure.
    @Test func aProcedureWithoutItsLinkedPlaceFails() {
        var setup = PackageProcedureSetup(kind: .travel, center: .zero, destination: .zero)
        setup.notePlace(nil, of: Package.Location(rawKind: 6, value: 0x50, radius: 0))
        var missing = PackageProcedureMachine(setup: setup)
        #expect(missing.start().isEmpty)
        #expect(missing.state == .failed)
        #expect(missing.place.isLost)

        var gone = Self.travel(to: .other)
        #expect(gone.handle(.placeLost) == [.stop])
        #expect(gone.state == .failed)
    }

    /// Only the first centre's idle time counts, and then each activity end moves the
    /// centre on by one link.
    @Test func aSandboxCentreMovesOnAtTheActivityEndsAfterTheIdleTime() {
        var machine = Self.sandbox()
        let started = machine.start()
        #expect(started == [
            .seekNextPlace(after: Self.first.key), .seekActivities(machine.seatRequest)
        ])
        let step = PackagePlaceStep(reference: Self.second, point: [900, 0, 0], seconds: 4)
        #expect(machine.handle(.nextPlaceFound(step)).isEmpty)
        _ = machine.handle(.activitiesOffered([]))
        _ = machine.handle(.arrived)
        machine.sandbox.wander?.secondsLeft = 100
        _ = machine.handle(.clock(hours: 100))
        #expect(machine.handle(.tick(3)).isEmpty)
        #expect(!machine.handle(.clock(hours: 110))
            .contains(.seekNextPlace(after: Self.second.key)))
        _ = machine.handle(.activitiesOffered([]))
        _ = machine.handle(.arrived)
        machine.sandbox.wander?.secondsLeft = 100
        #expect(machine.handle(.tick(1)).isEmpty)
        #expect(machine.center == .zero, "the activity still runs")
        let moved = machine.handle(.clock(hours: 120))
        #expect(moved == [
            .endActivity(.wandering), .seekNextPlace(after: Self.second.key),
            .seekActivities(machine.seatRequest)
        ])
        #expect(machine.center == [900, 0, 0])
        #expect(machine.placeReference == Self.second)
        #expect(machine.needsPlace(machine.center), "the actor is checked against it once")
        _ = machine.handle(.placed(machine.center, actor: [900, 0, 0]))
        #expect(!machine.needsPlace(machine.center))
        // A later reference needs no idle time of its own, and the last one stays.
        let last = PackagePlaceStep(reference: Self.first, point: .zero, seconds: nil)
        #expect(machine.handle(.nextPlaceFound(last)).isEmpty)
        #expect(machine.moveAlongChain() == [.seekNextPlace(after: Self.first.key)])
        #expect(machine.center == .zero)
        #expect(machine.handle(.nextPlaceFound(nil)).isEmpty)
        #expect(machine.moveAlongChain().isEmpty)
    }

    @Test func aFirstCentreWithoutAnIdleTimeStays() {
        var machine = Self.sandbox()
        _ = machine.start()
        let step = PackagePlaceStep(reference: Self.second, point: [900, 0, 0], seconds: nil)
        _ = machine.handle(.nextPlaceFound(step))
        _ = machine.handle(.tick(1000))
        #expect(machine.moveAlongChain().isEmpty)
        #expect(machine.center == .zero)
    }

    @Test func onlyTheTwoPlainMarkersAreMarkers() {
        #expect(PackagePlaceReference.isPlainMarker(base: FormID(0x34)))
        #expect(PackagePlaceReference.isPlainMarker(base: FormID(0x3B)))
        #expect(!PackagePlaceReference.isPlainMarker(base: FormID(0x32)))
        #expect(!PackagePlaceReference.isPlainMarker(base: FormID(0x100)))
    }
}
