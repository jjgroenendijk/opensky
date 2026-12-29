// The flight of an actor outside combat: when it runs, where to, and when it ends. Rules:
// docs/skyrim/combat/fleeing.md#outside-a-fight.

@testable import OpenSkyAIPackages
import OpenSkyEngineTesting
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct ActorFlightTests {
    private static let guardKey = PackageRuntimeFixture.key(0x700)
    private static let actor = PackageRuntimeFixture.key(0x500)

    private static func senses(
        foe: SIMD3<Float>? = SIMD3(100, 0, 0), detected: Bool = true, hostile: Bool = false
    ) -> FlightSenses {
        FlightSenses(
            actor: .zero, isIndoors: false, isHostileToPlayer: hostile,
            threats: foe.map {
                [guardKey: FlightThreatSense(feet: $0, isDetected: detected)]
            } ?? [:]
        )
    }

    private static func door(_ x: Float, usable: Bool = true) -> FlightDoor {
        FlightDoor(
            point: SIMD3(x, 0, 0), arrival: SIMD3(x, 9, 0), space: .interior(FormID(0x90)),
            isUsable: usable
        )
    }

    @Test func theDistancesAreTheGameSettings() {
        #expect(FlightDistances.vanilla.exterior == 5000)
        #expect(FlightDistances.vanilla.interior == 3000)
    }

    @Test func itRunsAtOnceAndLooksForADoorEveryTwentySeconds() {
        var flight = ActorFlight(from: Self.guardKey)
        let foe = SIMD3<Float>(100, 0, 0)
        #expect(
            flight.advance(Self.senses(), by: 0.1, distances: .vanilla)
                == .run(from: foe, looksForDoor: true)
        )
        flight.started(toDoor: false)
        #expect(flight.advance(Self.senses(), by: 10, distances: .vanilla) == .none)
        #expect(
            flight.advance(Self.senses(), by: 10, distances: .vanilla)
                == .run(from: foe, looksForDoor: true)
        )
    }

    @Test func aThreatUnseenForThirtySecondsIsForgottenAndTheFlightEndsFiveLater() {
        var flight = ActorFlight(from: Self.guardKey)
        let unseen = Self.senses(foe: SIMD3(9000, 0, 0), detected: false)
        _ = flight.advance(unseen, by: 29, distances: .vanilla)
        #expect(!flight.threats.isEmpty)
        #expect(flight.advance(unseen, by: 1, distances: .vanilla) == .none)
        #expect(flight.threats.isEmpty)
        #expect(flight.advance(unseen, by: 4, distances: .vanilla) == .end)
    }

    @Test func aFoeOfThePlayerKeepsFleeing() {
        var flight = ActorFlight(from: Self.guardKey)
        let gone = Self.senses(foe: nil, hostile: true)
        #expect(flight.advance(gone, by: 60, distances: .vanilla) == .none)
    }

    @Test func aDoorMustBeUsableNearAndNotAtTheFoe() {
        let foe = SIMD3<Float>(1000, 0, 0)
        let doors = [
            Self.door(-2000), Self.door(-300), Self.door(-200, usable: false),
            Self.door(-4001), Self.door(900)
        ]
        let outdoors = ActorFlight.doors(among: doors, actor: .zero, foe: foe, isIndoors: false)
        #expect(outdoors.map(\.point.x) == [-300, -2000])
        let indoors = ActorFlight.doors(
            among: [Self.door(800)], actor: .zero, foe: foe, isIndoors: true
        )
        #expect(indoors.count == 1, "200 units from the foe is enough indoors")
    }

    /// The nearest foe starts the run, and every foe shapes its path.
    @Test func aRunAwayReadsEveryThreat() {
        let other = PackageRuntimeFixture.key(0x701)
        var flight = ActorFlight(from: Self.guardKey)
        flight.add(other)
        var senses = Self.senses()
        senses.threats[other] = FlightThreatSense(feet: SIMD3(0, 900, 0), isDetected: true)
        let step = flight.advance(senses, by: 0.1, distances: .vanilla)
        #expect(step == .run(from: SIMD3(100, 0, 0), looksForDoor: true))
        let outdoors = flight.search(senses, headsForDoor: false)
        #expect(outdoors.threats == [SIMD3(100, 0, 0), SIMD3(0, 900, 0)])
        #expect(outdoors.clearance == 2500)
        senses.isIndoors = true
        #expect(flight.search(senses, headsForDoor: true).clearance == 600)
    }

    private func session() throws -> (PackageCoordinator, FakePackageWorld) {
        let world = FakePackageWorld()
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x610)]
        world.flightThreats = [
            Self.guardKey: FlightThreatSense(feet: SIMD3(100, 0, 0), isDetected: true)
        ]
        let base = try PackageRuntimeFixture.actorBase(id: 0x610, packages: [])
        let coordinator = PackageCoordinator(world: world, data: PackageSessionData(
            store: PackageStore(
                packages: [],
                actorTemplates: ActorTemplateResolver(actors: [0x610: base], leveledActors: [:])
            ), conditionFunctions: .standard
        ))
        coordinator.advance(by: 1)
        return (coordinator, world)
    }

    @Test func aFlightTakesTheActorFromItsPackageAndGivesItBack() throws {
        let (coordinator, world) = try session()
        #expect(!coordinator.startFlight(of: Self.guardKey, from: Self.actor), "not loaded")
        #expect(coordinator.startFlight(of: Self.actor, from: Self.guardKey))
        #expect(coordinator.isFleeing(Self.actor))
        #expect(coordinator.isSuspended(Self.actor))
        coordinator.advanceFlights(by: 0.1)
        let search = try #require(world.limits.last?.flight)
        #expect(!search.headsForDoor)
        #expect(search.threats == [SIMD3(100, 0, 0)])
        #expect(world.gaits.last == .run)
        coordinator.movementSettled(actor: Self.actor, reason: .arrival)
        world.flightThreats = [:]
        coordinator.advanceFlights(by: 5)
        #expect(!coordinator.isFleeing(Self.actor))
        #expect(!coordinator.isSuspended(Self.actor))
    }

    @Test func aFlightTakesTheNearestDoor() throws {
        let (coordinator, world) = try session()
        world.flightDoors = [Self.door(-900), Self.door(-400)]
        coordinator.startFlight(of: Self.actor, from: Self.guardKey)
        coordinator.advanceFlights(by: 0.1)
        #expect(world.moves.last == SIMD3(-400, 9, 0))
        #expect(world.limits.last?.flight?.headsForDoor == true)
    }

    @Test func aFightReplacesTheFlight() throws {
        let (coordinator, world) = try session()
        coordinator.startFlight(of: Self.actor, from: Self.guardKey)
        world.activity = .fighting
        coordinator.advanceFlights(by: 0.1)
        #expect(!coordinator.isFleeing(Self.actor))
        #expect(!coordinator.startFlight(of: Self.actor, from: Self.guardKey))
    }

    @Test func theEndOfAThreatEndsTheFlightsFromIt() throws {
        let (coordinator, world) = try session()
        defer { withExtendedLifetime(world) {} }
        coordinator.startFlight(of: Self.actor, from: Self.guardKey)
        coordinator.endFlights(from: PackageRuntimeFixture.key(0x701))
        #expect(coordinator.isFleeing(Self.actor))
        coordinator.endFlights(from: Self.guardKey)
        #expect(!coordinator.isFleeing(Self.actor))
        #expect(!coordinator.isSuspended(Self.actor))
    }

    @Test func thePluginSettingsSetTheFlightDistances() throws {
        let store = try GameSettingFixture.store([
            "fFleeDistanceExterior": .float(700), "fFleeDistanceInterior": .float(90)
        ])
        let distances = FlightDistances.resolve(store: store)
        #expect(distances.tooNear(isIndoors: false) == 700)
        #expect(distances.tooNear(isIndoors: true) == 90)
    }
}
