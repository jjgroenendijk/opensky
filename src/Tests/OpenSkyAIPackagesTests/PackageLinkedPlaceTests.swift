// A package near a linked reference fails without the reference and tries again at each
// update (docs/skyrim/ai/package-schedules.md). Synthetic records only.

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
struct PackageLinkedPlaceTests {
    private static let actor = PackageRuntimeFixture.key(0x500)
    private static let post = PackageRuntimeFixture.key(0x900)
    private static let place = PackagePlace(
        point: SIMD3(700, 0, 0), radius: 10,
        reference: PackagePlaceReference(key: post, kind: .other)
    )

    private let world = FakePackageWorld()
    private let coordinator: PackageCoordinator

    init() throws {
        let package = try PackageRuntimeFixture.package(
            id: 0x130, editorID: "WalkToPost", procedureNames: ["Travel"],
            dataInputs: [Package.DataInput(index: 0, type: "PLDT", value: .location(
                Package.Location(rawKind: 6, value: 0x50, radius: 10)
            ))]
        )
        let actors: [UInt32: ActorBase] = try [
            0x610: PackageRuntimeFixture.actorBase(id: 0x610, packages: [0x130])
        ]
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x610)]
        coordinator = PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: [package],
                actorTemplates: ActorTemplateResolver(actors: actors, leveledActors: [:])
            ), conditionFunctions: .standard)
        )
    }

    @Test func thePackageStartsOnceItsLinkedReferenceIsThere() {
        for _ in 0 ..< 3 {
            coordinator.advance(by: 0.1)
        }
        #expect(world.moves.isEmpty)
        #expect(world.scriptEvents == [.begin], "the package starts once and does not end")
        #expect(coordinator.executions[Self.actor]?.isDone == false)
        world.linkedPlace = Self.place
        world.positions[Self.post] = Self.place.point
        coordinator.advance(by: 0.1)
        #expect(world.moves == [Self.place.point])
    }

    @Test func aLostReferenceIsReadAgainFromTheLink() {
        world.linkedPlace = Self.place
        world.positions[Self.post] = Self.place.point
        coordinator.advance(by: 0.1)
        world.missing = [Self.post]
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions[Self.actor]?.runner.goesOn == false)
        world.linkedPlace = nil
        coordinator.advance(by: 0.1)
        #expect(coordinator.executions[Self.actor]?.runner.goesOn == true)
        #expect(world.stops == [Self.actor])
    }

    /// A Travel that succeeded is tested again at each update.
    @Test func anActorThatLeavesItsPlaceWalksBack() throws {
        world.linkedPlace = PackagePlace(
            point: SIMD3(700, 0, 0), radius: 10,
            reference: PackagePlaceReference(key: Self.post, kind: .marker, endHeading: 1)
        )
        world.positions[Self.post] = Self.place.point
        coordinator.advance(by: 0.1)
        let leaf = try #require(coordinator.executions[Self.actor]?.runner.runningNodes.first)
        world.positions[Self.actor] = Self.place.point
        coordinator.step(Self.actor, with: .arrived, leaf: leaf)
        coordinator.advance(by: 0.1)
        #expect(world.moves == [Self.place.point], "it stands in its place")
        #expect(coordinator.executions[Self.actor]?.runner.hasEnded == true)

        world.positions[Self.actor] = SIMD3(600, 0, 0)
        coordinator.advance(by: 0.1)
        #expect(world.moves == [Self.place.point, Self.place.point])
        #expect(world.scriptEvents == [.begin, .end], "the end comes once")
    }
}
