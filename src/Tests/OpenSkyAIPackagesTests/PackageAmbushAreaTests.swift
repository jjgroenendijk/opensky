// Whom a running Ambush package waits for, by its `PLD2`
// (docs/skyrim/ai/detection.md#ambush-packages).

@testable import OpenSkyAIPackages
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import Testing

@MainActor
struct PackageAmbushAreaTests {
    private static let actor = ReferenceKey.plugin(name: "skyrim.esm", objectID: 0x500)

    private static func area(
        of location: Package.Location?, kind: Package.Kind = .unknown(9),
        space: SceneSpace? = nil
    ) throws -> PackageAmbushArea? {
        let package = try PackageRuntimeFixture.package(
            id: 0x101, editorID: "Ambush", dataInputs: [
                Package.DataInput(index: 0, type: "PLDT", value: .location(Self.location(0x999)))
            ],
            kind: kind, ambushLocation: location
        )
        let base = try PackageRuntimeFixture.actorBase(id: 0x600, packages: [0x101])
        let world = FakePackageWorld()
        world.spaces[Self.actor] = space
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x600)]
        let coordinator = PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: [package],
                actorTemplates: ActorTemplateResolver(actors: [0x600: base], leveledActors: [:])
            ), conditionFunctions: .standard)
        )
        coordinator.advance()
        return coordinator.ambushArea(of: Self.actor)
    }

    private static func location(_ id: UInt32, kind: Int32 = 0) -> Package.Location {
        Package.Location(rawKind: kind, value: id, radius: 300)
    }

    @Test func theSecondLocationGivesThePlaceAndItsRadius() throws {
        let area = try Self.area(of: Self.location(0x700))
        guard case let .within(center, radius, _) = area else {
            Issue.record("no place")
            return
        }
        #expect(center == FakePackageWorld.place)
        #expect(radius == 300)
        #expect(try Self.area(of: Self.location(0x998)) == .unmatched)
    }

    @Test func withoutASecondLocationEveryoneMatches() throws {
        #expect(try Self.area(of: nil) == .everyone)
        #expect(try Self.area(of: Self.location(0, kind: 3)) == .everyone, "no editor location")
    }

    @Test func aCellMatchesEveryoneInIt() throws {
        let cell = Self.location(0x50, kind: 1)
        #expect(try Self.area(of: cell, space: .interior(FormID(0x50))) == .everyone)
        #expect(try Self.area(of: cell, space: .interior(FormID(0x51))) == .unmatched)
        #expect(try Self.area(of: cell, space: .worldspace("tamriel")) == .unmatched)
    }

    @Test func anotherPackageTypeHasNoAmbushArea() throws {
        #expect(try Self.area(of: nil, kind: .package) == nil)
        #expect(PackageCoordinator(world: nil, data: nil).ambushArea(of: Self.actor) == nil)
    }
}
