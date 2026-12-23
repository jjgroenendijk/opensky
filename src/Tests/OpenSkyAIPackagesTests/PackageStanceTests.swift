// What a running package's flags ask at each update: always sneak while standing too,
// the weapon held drawn, and services near the player. Synthetic records only.

@testable import OpenSkyAIPackages
import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import Testing

@MainActor
struct PackageStanceTests {
    private static let actor = PackageRuntimeFixture.key(0x500)

    @Test func alwaysSneakCrouchesAStandingActorUntilItFights() throws {
        let (coordinator, world) = try Self.coordinator(flags: [.alwaysSneak])
        coordinator.advance()
        coordinator.advance(by: 0.1)
        #expect(world.sneakChanges == [true], "one change, not one per update")
        world.activity = .fighting
        coordinator.advance(by: 0.1)
        #expect(world.sneakChanges == [true, false])
    }

    @Test func aWanderingPackageNamesNoLookTarget() throws {
        let (coordinator, _) = try Self.coordinator(flags: [])
        coordinator.advance()
        #expect(coordinator.packageLook(of: Self.actor).exact == nil)
        #expect(coordinator.packageLook(of: .player) == .none)
    }

    /// An actor that leaves the simulation stops sneaking, so it does not crouch when back.
    @Test func aSneakingActorThatLeavesIsLetGo() throws {
        let (coordinator, world) = try Self.coordinator(flags: [.alwaysSneak])
        coordinator.advance()
        world.residents = []
        for _ in 0 ..< PackageCoordinator.departureGraceFrames {
            coordinator.advance(by: 0.1)
        }
        #expect(world.sneakChanges == [true, false])
        #expect(coordinator.sneakingActors.isEmpty)
    }

    /// A walker that moves into the next cell during a grid shift is missing for a few slow
    /// frames. It keeps its package, so its walk does not start again.
    @Test func anActorMissingForAFewSlowFramesStays() throws {
        let (coordinator, world) = try Self.coordinator(flags: [.alwaysSneak])
        coordinator.advance()
        let residents = world.residents
        world.residents = []
        for _ in 0 ..< 3 {
            coordinator.advance(by: 5)
        }
        world.residents = residents
        coordinator.advance(by: 0.1)
        #expect(world.sneakChanges == [true])
        #expect(coordinator.sneakingActors == [Self.actor])
    }

    @Test func weaponDrawnHoldsTheWeaponOut() throws {
        let (coordinator, world) = try Self.coordinator(flags: [.weaponDrawn])
        coordinator.advance()
        #expect(coordinator.weaponDrawnActors() == [Self.actor])
        let (plain, plainWorld) = try Self.coordinator(flags: [])
        plain.advance()
        #expect(plain.weaponDrawnActors().isEmpty)
        withExtendedLifetime((world, plainWorld)) {}
    }

    /// Weapons unequipped empties the hands once as the Travel step ends, and the actor gets
    /// its weapon back when the package no longer runs.
    @Test func weaponsUnequippedEmptiesTheHandsAfterATravel() throws {
        let (coordinator, world) = try Self.coordinator(
            flags: [.weaponsUnequipped], travels: true
        )
        coordinator.advance()
        #expect(world.actions.isEmpty)
        coordinator.movementSettled(actor: Self.actor, reason: .arrival)
        coordinator.advance(by: 0.1)
        coordinator.advance(by: 0.1)
        #expect(world.actions == [.emptyHands])
        coordinator.runtime?.unregister(actor: Self.actor)
        coordinator.applyStances()
        #expect(world.actions == [.emptyHands, .equipBestWeapon])
        coordinator.applyStances()
        #expect(world.actions.count == 2)
    }

    /// Near the player the flags end nothing. When the player went away and comes back, the
    /// same package wins again and starts from its beginning.
    @Test func servicesWithPlayerNearStartAgainOnlyAfterThePlayerWentAway() throws {
        let (coordinator, world) = try Self.coordinator(
            flags: [.offersServices, .continueIfPlayerNear]
        )
        coordinator.advance()
        coordinator.advance(by: 0.1)
        coordinator.advance(by: 0.1)
        #expect(world.scriptEvents == [.begin])
        let residents = world.residents
        world.residents = []
        for _ in 0 ..< PackageCoordinator.departureGraceFrames {
            coordinator.advance(by: 0.1)
        }
        #expect(coordinator.executions.isEmpty)
        world.residents = residents
        coordinator.advance(by: 0.1)
        #expect(world.scriptEvents == [.begin, .begin])
        #expect(coordinator.runtime?.currentPackage(for: Self.actor) != nil)
    }

    @Test func aServicePackageInAnOwnedCellEndsOnceWhenItsCellUnloads() throws {
        #expect(try Self.eventsAfterLeaving(cellStaysLoaded: false) == [.begin, .end])
        #expect(try Self.eventsAfterLeaving(cellStaysLoaded: true) == [.begin])
        #expect(try Self.eventsAfterLeaving(cellStaysLoaded: false, ownsCell: false) == [.begin])
        #expect(try Self.eventsAfterLeaving(
            cellStaysLoaded: false, flags: .continueIfPlayerNear
        ) == [.begin], "one of the two flags does nothing")
    }

    /// The events of an actor that is loaded, then away for long.
    private static func eventsAfterLeaving(
        cellStaysLoaded: Bool, ownsCell: Bool = true,
        flags: Package.GeneralFlags = [.offersServices, .continueIfPlayerNear]
    ) throws -> [PackageScriptEvent.Kind] {
        let (coordinator, world) = try coordinator(flags: flags)
        world.ownedCell = ownsCell ? .interior(FormID(0x900)) : nil
        coordinator.advance()
        coordinator.advance(by: 0.1)
        world.residents = []
        world.ownedCell = nil
        world.ownedCellIsLoaded = cellStaysLoaded
        for _ in 0 ..< PackageCoordinator.departureGraceFrames * 2 {
            coordinator.advance(by: 0.1)
        }
        return world.scriptEvents
    }

    private static func coordinator(
        flags: Package.GeneralFlags, travels: Bool = false
    ) throws -> (PackageCoordinator, FakePackageWorld) {
        let packages = try [PackageRuntimeFixture.package(
            id: 0x120, editorID: "Stand", procedureNames: [travels ? "Travel" : "Wait"],
            dataInputs: travels ? [Package.DataInput(index: 0, type: "PLDT", value: .location(
                Package.Location(rawKind: 0, value: 0x700, radius: 0)
            ))] : [],
            flags: flags
        )]
        let actors: [UInt32: ActorBase] = try [
            0x620: PackageRuntimeFixture.actorBase(id: 0x620, packages: [0x120])
        ]
        let world = FakePackageWorld()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x620)]
        let coordinator = PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: packages,
                actorTemplates: ActorTemplateResolver(actors: actors, leveledActors: [:])
            ), conditionFunctions: .standard)
        )
        return (coordinator, world)
    }
}
