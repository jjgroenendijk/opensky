// What a dragon does with the walks of its package: it walks, comes down first, waits, or
// flies (docs/skyrim/world/dragon-package-flight.md#travel).

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PackageFlyerOrderTests {
    private static let dragon = PackageRuntimeFixture.key(0x500)
    private static let travel = FormID(0x102)
    private static let patrol = FormID(0x103)
    private static let place = PackageRuntimeFixture.key(0x910)

    /// A coordinator whose dragon runs `package` from `phase` on.
    private func run(
        _ package: FormID, in phase: DragonFlightPhase,
        world prepare: (FakePackageWorld) -> Void = { _ in }
    ) throws -> (PackageCoordinator, FakePackageWorld) {
        let (coordinator, world) = try PackageCoordinatorTests.coordinator()
        world.flies = true
        world.flightPhase = phase
        world.placeReference = PackagePlaceReference(key: Self.place, kind: .other)
        world.positions[Self.place] = FakePackageWorld.place
        prepare(world)
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        coordinator.advance()
        let owner = PackageOverrideOwner(source: FormID(0x4000), slot: 0)
        let override = PackageOverride(packages: [package], owner: owner, aliasQuest: nil)
        #expect(coordinator.runOverride(override, actor: Self.dragon) == .running)
        return (coordinator, world)
    }

    @Test(arguments: [
        (DragonFlightPhase.grounded, PackageFlyerOrder.walk, PackageFlyerOrder.walk),
        (.takingOff, .comeDown, .wait), (.cruising, .comeDown, .comeDown),
        (.hovering, .comeDown, .comeDown), (.landing, .comeDown, .wait),
        (.perched, .comeDown, .fly)
    ])
    func theOrderFollowsThePhase(
        phase: DragonFlightPhase, travel: PackageFlyerOrder, patrol: PackageFlyerOrder
    ) {
        #expect(PackageFlyerOrder.of(.travel, toSkyMarker: false, in: phase) == travel)
        #expect(PackageFlyerOrder.of(.patrol, toSkyMarker: false, in: phase) == patrol)
        #expect(PackageFlyerOrder.of(.patrol, toSkyMarker: true, in: phase) == .fly)
        #expect(PackageFlyerOrder.of(.sandbox, toSkyMarker: false, in: phase) == .fly)
    }

    @Test(arguments: [travel, patrol])
    func aDragonOnTheGroundWalks(package: FormID) throws {
        let (coordinator, world) = try run(package, in: .grounded)
        #expect(coordinator.flightTarget(of: Self.dragon) == .ground)
        #expect(world.moves.count == 1)
    }

    /// It lands first, and walks once it is down.
    @Test(arguments: [travel, patrol])
    func aCruisingDragonLandsThenWalks(package: FormID) throws {
        let (coordinator, world) = try run(package, in: .cruising)
        #expect(coordinator.flightTarget(of: Self.dragon) == .ground)
        world.flightPhase = .landing
        coordinator.advance(by: 0.1)
        #expect(world.moves.isEmpty)
        world.flightPhase = .grounded
        coordinator.advance(by: 0.1)
        coordinator.advance(by: 0.1)
        #expect(world.moves.count == 1)
    }

    @Test func aTravelToASkyMarkerKeepsTheFlight() throws {
        let (coordinator, world) = try run(Self.travel, in: .cruising) {
            $0.skyMarkerReferences = [Self.place]
        }
        let kept = try #require(coordinator.flightTarget(of: Self.dragon))
        #expect(kept != .ground)
        coordinator.advance(by: 0.1)
        #expect(coordinator.flightTarget(of: Self.dragon) == kept)
        #expect(world.moves.isEmpty)
    }

    /// Each Sky Marker becomes the flight target in turn, with its heading and the patrol's
    /// radius.
    @Test func aPatrolFliesFromSkyMarkerToSkyMarker() throws {
        let markers = FakePackageWorld.patrol.map { SkyMarker(point: $0, yaw: 2) }
        let (coordinator, world) = try run(Self.patrol, in: .grounded) { $0.skyMarkers = markers }
        for marker in markers.prefix(2) {
            guard case let .skyMarker(target, _)? = coordinator.flightTarget(of: Self.dragon)
            else {
                Issue.record("the dragon does not fly to its Sky Marker")
                return
            }
            #expect(target == marker)
            coordinator.flightArrived(Self.dragon)
        }
        #expect(world.moves.isEmpty)
    }

    @Test func aPatrolFromASkyMarkerToAnOrdinaryOneLands() throws {
        let (coordinator, world) = try run(Self.patrol, in: .cruising) {
            $0.skyMarkers = [SkyMarker(point: FakePackageWorld.patrol[0], yaw: 2)]
        }
        coordinator.flightArrived(Self.dragon)
        #expect(coordinator.flightTarget(of: Self.dragon) == .ground)
        world.flightPhase = .grounded
        coordinator.advance(by: 0.1)
        #expect(world.moves == [FakePackageWorld.patrol[1]])
    }
}
