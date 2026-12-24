// What the coordinator tells a running guard about its intruder: whether it knows of it,
// faces it, and has it in its cell (docs/skyrim/ai/aggro-radius.md). Synthetic records only.

@testable import OpenSkyAIPackages
import OpenSkyCombatInterface
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
import OpenSkyWorldConditions
import OpenSkyWorldInterface
@testable import OpenSkyWorldState
import OpenSkyWorldTesting
import simd
import Testing

@MainActor
struct PackageGuardSensesTests {
    private static let actor = PackageRuntimeFixture.key(0x500)
    private static let intruder = PackageRuntimeFixture.key(0x501)
    nonisolated private static let house = SceneSpace.interior(FormID(0x800))
    nonisolated private static let tamriel = SceneSpace.worldspace("tamriel")

    private let world = FakePackageWorld()
    private let coordinator: PackageCoordinator

    /// A guard at its point. It warns inside 900 units and never attacks at once.
    init() throws {
        var package = try PackageRuntimeFixture.package(
            id: 0x130, editorID: "GuardThePost", procedureNames: ["Guard"],
            dataInputs: [
                Package.DataInput(index: 0, type: "PLDT", value: .location(
                    Package.Location(rawKind: 0, value: 0x700, radius: 0)
                )),
                Package.DataInput(index: 1, type: "PTDA", value: .target(
                    Package.Target(rawKind: 0, value: 0x501, countOrDistance: 0)
                )),
                Package.DataInput(index: 2, type: "CNAM", value: .float(900))
            ]
        )
        package.details.branches = try [
            PackageProcedureTreeTests.procedure("Guard", inputs: [0, 1, 2])
        ]
        let actors: [UInt32: ActorBase] = try [
            0x610: PackageRuntimeFixture.actorBase(id: 0x610, packages: [0x130])
        ]
        world.residents = try [PackageRuntimeFixture.residentActor(0x500, base: 0x610)]
        world.suspects = [Self.intruder]
        world.positions = [Self.actor: FakePackageWorld.place, Self.intruder: [400, 0, 0]]
        coordinator = PackageCoordinator(
            world: world,
            data: PackageSessionData(store: PackageStore(
                packages: [package],
                actorTemplates: ActorTemplateResolver(actors: actors, leveledActors: [:])
            ), conditionFunctions: .standard)
        )
    }

    private func arrive() {
        coordinator.advance()
        coordinator.movementSettled(actor: Self.actor, reason: .arrival)
        coordinator.advance(by: 0.1)
    }

    @Test func detectionTracksTheIntruderOfAGuard() {
        #expect(coordinator.guardSuspects.isEmpty)
        world.suspects = [.player, Self.intruder]
        world.positions[.player] = [5000, 0, 0]
        arrive()
        #expect(coordinator.guardSuspects == [Self.actor: [Self.intruder]])
        #expect(world.suspectQueries.last?.suspiciousOf?.value == 0x501)
    }

    /// What every guard asks about an actor is read once in a frame, and again in the next.
    @Test func guardsShareTheFactsOfAFrame() throws {
        let second = PackageRuntimeFixture.key(0x502)
        try world.residents?.append(PackageRuntimeFixture.residentActor(0x502, base: 0x610))
        world.positions[second] = FakePackageWorld.place
        coordinator.advance()
        coordinator.movementSettled(actor: Self.actor, reason: .arrival)
        coordinator.movementSettled(actor: second, reason: .arrival)
        for _ in 0 ..< 2 {
            let (reads, asked) = (world.candidateReads, world.suspectQueries.count)
            coordinator.advance(by: 0.1)
            #expect(world.suspectQueries.count == asked + 2)
            #expect(world.candidateReads == reads + 1)
        }
    }

    /// The first suspect inside the search is chosen, not the nearest. A nearer one takes
    /// its place only once the guard warns.
    @Test func aWarningGuardTurnsToANearerSuspect() {
        let far = PackageRuntimeFixture.key(0x502)
        world.suspects = [far, Self.intruder]
        world.positions[far] = [800, 0, 0]
        arrive()
        #expect(world.actions == [.threaten(far)])
        coordinator.advance(by: 0.1)
        #expect(world.actions == [.threaten(far), .watchIntruder(Self.intruder)])
        coordinator.advance(by: 0.1)
        #expect(world.actions.count == 2)
    }

    @Test func aSuspectOutsideTheSearchIsLeftAlone() {
        world.positions[Self.intruder] = [100, 0, 1000]
        arrive()
        #expect(world.actions.isEmpty)
    }

    @Test func theWarningEndsWhenTheIntruderGoesDown() {
        arrive()
        world.downActors = [Self.intruder]
        world.suspects = []
        coordinator.advance(by: 0.1)
        #expect(world.actions
            == [.threaten(Self.intruder), .endWarning(Self.intruder, sheathes: true)])
    }

    @Test func aGuardActsOnlyOnAnIntruderItKnowsOf() {
        world.awareness = .unaware
        arrive()
        #expect(world.actions.isEmpty)
        world.awareness = .noticed
        coordinator.advance(by: 0.1)
        #expect(world.actions == [.threaten(Self.intruder)])
    }

    /// The warning waits until the guard has turned to the intruder.
    @Test func aGuardTurnsBeforeItWarns() {
        world.turnLeft = 2
        arrive()
        coordinator.advance(by: AggroWarningSettings.vanilla.warningSeconds)
        coordinator.advance(by: 0.1)
        #expect(world.actions == [.threaten(Self.intruder)])
        world.turnLeft = 0
        coordinator.advance(by: 0.1)
        #expect(world.actions == [.threaten(Self.intruder), .warn(Self.intruder)])
    }

    /// Past the warn distance the guard goes on only with an intruder in the cell of its
    /// point: the whole interior, or one square of 4096 units outdoors.
    @Test(arguments: [
        (Self.tamriel, Self.tamriel, Float(4000), true), (Self.tamriel, Self.tamriel, 4200, false),
        (Self.house, Self.house, 9000, true), (Self.house, Self.tamriel, 4000, false)
    ])
    func aWarningGuardKeepsAnIntruderInTheCell(
        guardSpace: SceneSpace, intruderSpace: SceneSpace, x: Float, isKept: Bool
    ) {
        world.spaces = [Self.actor: guardSpace, Self.intruder: intruderSpace]
        arrive()
        #expect(world.actions == [.threaten(Self.intruder)])
        world.positions[Self.intruder] = [x, 0, 0]
        coordinator.advance(by: 0.1)
        let ended = world.actions.contains(.endWarning(Self.intruder, sheathes: true))
        #expect(ended == !isKept)
    }
}
