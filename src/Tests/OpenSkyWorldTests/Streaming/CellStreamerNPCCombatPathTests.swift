// Which paths a fighter's move takes and refuses.
// Rules: docs/skyrim/ai/navigation-off-mesh.md#combat-paths.

import OpenSkyFormatsESM
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct CellStreamerNPCCombatPathTests {
    private static let actor = CellStreamerNPCMovementTests.actor

    @Test func aFighterWalksAndItsPathPointEndsWithTheWalk() throws {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        #expect(streamer.actors.npcPathPoint(of: Self.actor) == nil)
        let goal = SIMD3<Float>(150, 30, 0)
        #expect(streamer.actors.moveActor(Self.actor, to: goal, isCombat: true) == .started)
        #expect(streamer.actors.npcPathPoint(of: Self.actor) != nil)
        let last = try #require(streamer.actors.npcPathAhead(of: Self.actor).last)
        #expect(simd_distance(last, goal) < 1)
        #expect(streamer.actors.npcPathAhead(of: .generated(999)).isEmpty)
        streamer.actors.stopActor(Self.actor)
        #expect(streamer.actors.npcPathPoint(of: Self.actor) == nil)
        let end = try #require(streamer.actors.npcCombatPathEnd(of: Self.actor, to: goal))
        #expect(simd_distance(end, goal) < 1)
        #expect(streamer.actors.npcCombatPathEnd(of: .generated(999), to: goal) == nil)
        #expect(streamer.actors.npcStandsOnNavmesh(Self.actor))
        #expect(!streamer.actors.npcStandsOnNavmesh(.generated(999)))
    }

    /// The next cell is not loaded, so no combat path leads there or into it.
    @Test func aGoalInACellWithoutANavmeshFailsAtOnce() throws {
        let streamer = try CellStreamerNPCMovementTests.streamerWithWalker()
        let beside = SIMD3<Float>(-50, 30, 0)
        #expect(
            streamer.actors.moveActor(Self.actor, to: beside, isCombat: true)
                == .noPath(.targetProjection)
        )
        #expect(streamer.actors.npcCombatPathEnd(of: Self.actor, to: beside) == nil)
    }

    @Test func aPathThatEndsTooFarFromItsPointIsRefused() {
        let goal = SIMD3<Float>(300, 0, 0)
        func isUseful(_ end: Float, tolerance: Float?) -> Bool {
            CellNPCMovers.isUseful(
                end: SIMD3(end, 0, 0), from: .zero, to: goal, tolerance: tolerance
            )
        }
        #expect(isUseful(236, tolerance: 64))
        #expect(!isUseful(235, tolerance: 64))
        #expect(isUseful(65, tolerance: nil), "a partial path may bring the fighter nearer")
        #expect(!isUseful(64, tolerance: nil))
        #expect(CellNPCMovers.isUseful(end: .zero, from: .zero, to: SIMD3(64, 0, 0), tolerance: 64))
    }
}
