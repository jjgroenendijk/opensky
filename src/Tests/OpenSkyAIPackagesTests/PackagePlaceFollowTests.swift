// The place of a running procedure follows its reference, and a sandbox's centre moves on
// along the chain of links (docs/skyrim/ai/sandbox.md).

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import simd
import Testing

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

    @Test func aSandboxMeasuresFromTheNewCentreAtOnce() throws {
        var machine = Self.sandbox()
        _ = machine.start()
        _ = machine.handle(.activitiesOffered([]))
        _ = machine.handle(.arrived)
        #expect(machine.state == .sandboxing(.wandering))

        #expect(machine.handle(.placed([550, 0, 0], actor: .zero)).isEmpty)
        #expect(machine.seatRequest.center == [550, 0, 0])
        let commands = machine.handle(.placed([2000, 0, 0], actor: .zero))
        #expect(commands.first == .endActivity(.wandering))
        let goal = try #require(machine.lastGoal)
        #expect(commands.last == .move(to: goal))
        #expect(simd_distance(goal, [2000, 0, 0]) <= 500)
        // The walk goes on while its goal stays inside.
        #expect(machine.handle(.placed([2010, 0, 0], actor: .zero)).isEmpty)
    }

    @Test func aSandboxCentreMovesOnAfterTheIdleTime() {
        var machine = Self.sandbox()
        let started = machine.start()
        #expect(started == [
            .seekNextPlace(after: Self.first.key), .seekActivities(machine.seatRequest)
        ])
        let step = PackagePlaceStep(reference: Self.second, point: [900, 0, 0], seconds: 4)
        #expect(machine.handle(.nextPlaceFound(step)).isEmpty)
        #expect(machine.handle(.tick(3)).isEmpty)
        #expect(machine.center == .zero)
        let moved = machine.handle(.tick(1))
        #expect(moved == [.seekNextPlace(after: Self.second.key)])
        #expect(machine.center == [900, 0, 0])
        #expect(machine.placeReference == Self.second)
        #expect(machine.needsPlace(machine.center), "the actor is checked against it once")
        _ = machine.handle(.placed(machine.center, actor: [900, 0, 0]))
        #expect(!machine.needsPlace(machine.center))
        // The last reference of the chain keeps the centre.
        #expect(machine.handle(.nextPlaceFound(nil)).isEmpty)
        #expect(machine.handle(.tick(100)).isEmpty)
        #expect(machine.center == [900, 0, 0])
    }

    @Test func onlyTheTwoPlainMarkersAreMarkers() {
        #expect(PackagePlaceReference.isPlainMarker(base: FormID(0x34)))
        #expect(PackagePlaceReference.isPlainMarker(base: FormID(0x3B)))
        #expect(!PackagePlaceReference.isPlainMarker(base: FormID(0x32)))
        #expect(!PackagePlaceReference.isPlainMarker(base: FormID(0x100)))
    }
}
