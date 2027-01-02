// The player's graphs in a save: they go back at the drain point, and the first step after the
// load compares with the motion they were saved in.

@testable import OpenSkyBehavior
import OpenSkyEngineTesting
@testable import OpenSkyPlayer
@testable import OpenSkyRendering
import OpenSkyWorldInterface
import Testing

@MainActor
struct PlayerSavedGraphTests {
    private static func player() -> (PlayerCoordinator, FakePlayerWorld) {
        let world = FakePlayerWorld()
        let player = PlayerCoordinator(
            input: CameraInputState(), world: world,
            source: FakePlayerRigSource(fileSystem: InMemoryFileSource())
        )
        player.attach(
            graph: .fixture(), firstPerson: .failure(PlayerBehaviorGraphError.noGraph("first"))
        )
        return (player, world)
    }

    @Test func theGraphsGoBackAtTheDrainPoint() throws {
        let (player, world) = Self.player()
        let bridge = try #require(world.playerLocomotion)
        player.graph?.instance.activate()
        bridge.wasMoving = true
        let saved = try #require(player.savedGraphs())
        #expect(saved.graphs.count == 1 && saved.motion == .moving)

        player.restoreGraphs(saved)
        #expect(!bridge.wasMoving, "the graphs start again")
        #expect(player.savedGraphs() == saved, "a save before the drain keeps the part")
        player.drainClipLoads()
        #expect(player.waitingGraphs == nil)
        #expect(bridge.restoredMotion == .moving)
        bridge.reset()
        #expect(bridge.savedMotion == .moving, "the teleport of the load keeps it")
        bridge.takeRestoredMotion()
        #expect(bridge.wasMoving && !bridge.footing.isInAir)
    }

    @Test func aPartOfAnotherRaceIsDropped() {
        let (player, world) = Self.player()
        player.restoreGraphs(SavedActorGraphs(project: "wolf.hkx", graphs: [], motion: .inAir))
        player.drainClipLoads()
        #expect(player.waitingGraphs == nil)
        #expect(world.playerLocomotion?.restoredMotion == nil)
    }

    @Test func aFallInASaveLandsAfterTheLoad() {
        let bridge = LocomotionBridge(configuration: .synthetic)
        let motion: SavedGraphMotion = [.inAir, .swimming, .sneaking, .sprinting, .combatStance]
        bridge.restoredMotion = motion
        bridge.takeRestoredMotion()
        #expect(bridge.footing.isInAir)
        #expect(bridge.savedMotion == motion)
    }
}
