// An actor that a script or its schedule moved stands at its new place, not where it walked.
// Rules: docs/skyrim/scripting/papyrus-moveto.md#other-actors.

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyGameData
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd
import Testing

@MainActor
struct CellStreamerNPCPlacingTests {
    private static let actor = CellStreamerNPCMovementTests.actor
    private static let target = ReferenceTransformOverride(position: SIMD3(120, 60, 0))

    private static func walking() throws -> CellStreamer {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        #expect(streamer.actors.moveActor(actor, to: SIMD3(150, 30, 0)) == .started)
        return streamer
    }

    @Test func aMoveInTheMiddleOfAWalkWritesOnlyTheNewPlace() throws {
        let streamer = try Self.walking()
        var rests: [NPCMovementPersistence] = []
        streamer.actors.onNPCMovementPersist = { rests.append($0) }
        streamer.actors.placeMovedActor(Self.actor, at: Self.target)
        #expect(!streamer.actors.isActorWalking(Self.actor))
        #expect(streamer.actors.npcTransform(for: Self.actor) == Self.target)
        #expect(rests.map(\.transform) == [Self.target])
        #expect(rests.map(\.reason) == [.halt])
    }

    /// The build with the write draws the actor at its place, so nothing is added to it.
    @Test func theBuildWithTheMoveTakesOver() throws {
        let streamer = try Self.walking()
        streamer.actors.placeMovedActor(Self.actor, at: Self.target)
        #expect(streamer.npcMovementState.unbakedRests[Self.actor]?.count == 1)
        streamer.actors.advanceNPCMovement(frameTime: 1 / 60)
        #expect(streamer.npcMovementState.unbakedRests[Self.actor] == nil)
        let delta = try #require(streamer.actors.npcMovement.instanceDeltas()[0x9000])
        #expect(simd_length(delta.columns.3 - SIMD4(0, 0, 0, 1)) < 0.01)
    }

    @Test func anActorThatIsNotLoadedKeepsNoPose() throws {
        let streamer = try Self.walking()
        streamer.update(cameraPosition: SIMD3(200_000, 0, 0))
        #expect(streamer.residents.cellLocation(of: Self.actor) == nil)
        var rests = 0
        streamer.actors.onNPCMovementPersist = { _ in rests += 1 }
        streamer.actors.placeMovedActor(Self.actor, at: Self.target)
        #expect(streamer.actors.npcTransform(for: Self.actor) == nil)
        #expect(rests == 0)
    }

    @Test func aDepartedWalkerStopsAndTellsWhereItIs() throws {
        let streamer = try Self.walking()
        var rests = 0
        streamer.actors.onNPCMovementPersist = { _ in rests += 1 }
        let here = try #require(streamer.actors.npcTransform(for: Self.actor)).position
        #expect(streamer.actors.haltDepartedActor(Self.actor) == here)
        #expect(!streamer.actors.isActorWalking(Self.actor))
        #expect(streamer.actors.haltDepartedActor(Self.actor) == nil, "it stands now")
        #expect(rests == 0)
    }

    @Test func anActorThatComesBackDropsItsPoseUnlessTheBuildIsOld() throws {
        let streamer = try Self.walking()
        streamer.actors.placeMovedActor(Self.actor, at: Self.target)
        streamer.actors.standArrivedActor(Self.actor)
        #expect(streamer.actors.npcTransform(for: Self.actor) == Self.target)
        streamer.npcMovementState.unbakedRests = [:]
        streamer.actors.standArrivedActor(Self.actor)
        #expect(streamer.actors.npcTransform(for: Self.actor) == nil)
    }
}
