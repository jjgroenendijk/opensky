// A sandboxing actor goes on after a load with the activity, the list, and the weights of the
// save (docs/skyrim/ai/sandbox.md#weights).

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct SandboxSavedTests {
    private static let actor = PackageRuntimeFixture.key(0x500)
    private static let marker = PackageRuntimeFixture.key(0x901)
    private static let seat = place(0)

    /// One place of a bench.
    private static func place(_ index: Int) -> PackageSeat {
        PackageSeat(
            furniture: PackageRuntimeFixture.key(0x900), index: index,
            seat: FurnitureSeat(
                position: SIMD3(100, Float(index) * 50, 0), heading: 0,
                animationType: FurnitureSeat.sitAnimation, keyword: nil
            )
        )
    }

    private static let offers: [SandboxOffer] = [
        .seat(
            furniture: seat.furniture, index: 0, animation: FurnitureSeat.sitAnimation,
            isSpecial: false
        ),
        .idleMarker(marker, position: [200, 0, 0])
    ]

    private static func machine() -> PackageProcedureMachine {
        var setup = PackageProcedureSetup(kind: .sandbox, center: .zero, radius: 500)
        setup.sandbox = PackageSandboxSetup(settings: .vanilla, start: .zero)
        setup.seed = 7
        return PackageProcedureMachine(setup: setup)
    }

    /// The actor has 0.25 hours of `activity` left at 10 o'clock.
    private static func busy(
        with activity: SandboxActivity, _ change: (inout PackageProcedureMachine) -> Void = { _ in }
    ) -> PackageProcedureMachine {
        var machine = machine()
        _ = machine.start()
        _ = machine.handle(.clock(hours: 10, feet: .zero))
        machine.sandbox.offers = offers
        machine.sandbox.offersSecondsLeft = 2
        machine.sandbox.usedUp = [marker]
        machine.sandbox.weights.picked(activity)
        change(&machine)
        _ = machine.beginSandboxActivity(activity)
        machine.sandbox.hoursLeft = 0.25
        return machine
    }

    private static func loaded(
        _ saved: SavedPackageSandbox, gone: Set<ReferenceKey> = []
    ) -> PackageProcedureMachine {
        var machine = machine()
        machine.restoreSlots(of: saved)
        machine.restore(saved, gone: gone)
        return machine
    }

    @Test func aSitterTakesItsSeatAgainForTheHoursItHadLeft() {
        let old = Self.busy(with: .sitting) {
            $0.sandbox.seat = Self.seat
            $0.sandbox.seatActivity = .sitting
        }
        var machine = Self.loaded(old.savedSandbox(node: 0))
        #expect(machine.resumeSandbox() == [
            .reserveSeat(furniture: Self.seat.furniture, index: 0)
        ])
        #expect(machine.handle(.seatOffered(Self.seat)) == [.move(to: Self.seat.seat.root)])
        #expect(machine.handle(.arrived) == [.sit])
        #expect(machine.sandbox.hoursLeft == 0.25)
        #expect(machine.sandbox.length == old.sandbox.length)
        #expect(machine.sandbox.offers == Self.offers)
        #expect(machine.sandbox.usedUp == [Self.marker])
        #expect(machine.sandbox.weights == old.sandbox.weights)
        #expect(machine.sandbox.meals == old.sandbox.meals)
        #expect(machine.sandbox.nights == old.sandbox.nights)
        #expect(machine.sandbox.hours == 10)
    }

    @Test func anEaterOnASeatEatsOn() {
        let old = Self.busy(with: .eatStanding) {
            $0.sandbox.seat = Self.seat
            $0.sandbox.seatActivity = .eatSitting
        }
        var machine = Self.loaded(old.savedSandbox(node: 0))
        _ = machine.resumeSandbox()
        _ = machine.handle(.seatOffered(Self.seat))
        #expect(machine.handle(.arrived) == [.sit])
        #expect(machine.handle(.seated) == [.eat(.defaultFood)])
        #expect(machine.sandbox.hoursLeft == 0.25)
    }

    @Test func aWandererAndAMarkerUserGoOn() {
        var wanderer = Self.loaded(Self.busy(with: .wandering).savedSandbox(node: 0))
        #expect(wanderer.resumeSandbox().isEmpty)
        #expect(wanderer.state == .sandboxing(.wandering))
        #expect(wanderer.sandbox.hoursLeft == 0.25)
        let old = Self.busy(with: .idleMarker) {
            $0.sandbox.marker = Self.marker
            $0.sandbox.markerPoint = [200, 0, 0]
        }
        var user = Self.loaded(old.savedSandbox(node: 0))
        #expect(user.resumeSandbox() == [.move(to: [200, 0, 0])])
        _ = user.handle(.arrived)
        #expect(user.state == .sandboxing(.idleMarker))
        #expect(user.sandbox.hoursLeft == 0.25)
    }

    /// One entry of the list is gone, so the actor drops its activity.
    @Test func aGoneObjectMakesTheActorPickAgain() {
        let saved = Self.busy(with: .wandering).savedSandbox(node: 0)
        #expect(saved.objects == [Self.seat.furniture, Self.marker])
        var machine = Self.loaded(saved, gone: [Self.marker])
        #expect(machine.sandbox.offers == [Self.offers[0]])
        #expect(machine.resumeSandbox() == [.seekActivities(machine.seatRequest)])
        #expect(machine.seatRequest.isRetest, "the rest of the list still serves")
    }

    @Test func aTakenSeatWithoutAnotherPlaceMakesTheActorPickAgain() {
        let old = Self.busy(with: .sitting) {
            $0.sandbox.seat = Self.seat
            $0.sandbox.seatActivity = .sitting
        }
        var machine = Self.loaded(old.savedSandbox(node: 0))
        _ = machine.resumeSandbox()
        #expect(machine.handle(.seatOffered(nil)) == [.seekActivities(machine.seatRequest)])
        #expect(machine.sandbox.resumes == nil)
    }

    /// Another actor took the seat in the meantime, and the bench has one more place.
    @Test func theActorTakesAnotherPlaceOfTheSameFurniture() throws {
        let world = FakePackageWorld()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x610)]
        world.sandboxOffers = (0 ..< 500).map {
            .seat(
                furniture: Self.seat.furniture, index: $0,
                animation: FurnitureSeat.sitAnimation, isSpecial: false
            )
        }
        world.sandboxSeat = Self.seat
        let coordinator = try Self.coordinator(world)
        coordinator.advance()
        #expect(world.moves.last == Self.seat.seat.root)
        let saved = coordinator.savedRuns()
        #expect(saved[Self.actor]?.tree?.sandboxes.first?.activity?.seat?.index == 0)

        world.sandboxSeat = nil
        world.offeredSeat = Self.place(1)
        let loaded = try Self.coordinator(world)
        loaded.sessionReplaced()
        loaded.resumeRuns(saved)
        loaded.advance()
        #expect(world.moves.last == Self.place(1).seat.root)
        #expect(world.sandboxRequests.count == 1, "it does not pick again")
    }

    private static func coordinator(_ world: FakePackageWorld) throws -> PackageCoordinator {
        try PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: [PackageRuntimeFixture.package(
                    id: 0x130, editorID: "Lounge", procedureNames: ["Sandbox"]
                )],
                actorTemplates: ActorTemplateResolver(actors: [
                    0x610: PackageRuntimeFixture.actorBase(id: 0x610, packages: [0x130])
                ], leveledActors: [:])
            ), conditionFunctions: .standard)
        )
    }
}
