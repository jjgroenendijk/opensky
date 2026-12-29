// What a fight reads from the streamed navmesh.
// Rules: docs/skyrim/ai/navigation-off-mesh.md#combat-paths.

import OpenSkyFormatsESM
@testable import OpenSkyWorld
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct CellStreamerCombatReadsTests {
    private static let actor = CellStreamerNPCMovementTests.actor
    private static let stranger = ReferenceKey.generated(999)
    private static let near = SIMD3<Float>(60, 30, 0)
    private static let far = SIMD3<Float>(150, 150, 0)

    @Test func theLengthOfAWayCountsEveryLeg() throws {
        let actors = try CellStreamerNPCMovementTests.streamerWithWalker().actors
        func length(_ actor: ReferenceKey, to goal: SIMD3<Float>) -> Float? {
            actors.npcCombatPathLength(of: actor, to: goal, along: WalkLimits(), within: 64)
        }
        let way = try #require(length(Self.actor, to: SIMD3(150, 30, 0)))
        #expect(abs(way - 120) < 2)
        #expect(length(Self.stranger, to: Self.near) == nil)
        #expect(length(Self.actor, to: SIMD3(-50, 30, 0)) == nil)
    }

    @Test func aFighterReachesTheNearestOfItsGoalsFirst() throws {
        let actors = try CellStreamerNPCMovementTests.streamerWithWalker().actors
        let goals = [Self.far, Self.near]
        #expect(actors.npcFirstReached(of: Self.actor, among: goals, avoiding: []) == 1)
        #expect(actors.npcFirstReached(of: Self.stranger, among: goals, avoiding: []) == nil)
    }

    @Test func aSpotSearchStopsAtTheFirstSpotThatFits() throws {
        let actors = try CellStreamerNPCMovementTests.streamerWithWalker().actors
        let search = NavigationSpotSearch(zones: [], rules: NavigationCombatRules())
        let spot = actors.npcFirstSpot(for: Self.actor, search: search) { $0.x > 100 }
        #expect(try #require(spot).x > 100)
        #expect(actors.npcFirstSpot(for: Self.actor, search: search) { _ in false } == nil)
        #expect(actors.npcFirstSpot(for: Self.stranger, search: search) { _ in true } == nil)
    }

    @Test func aSearcherSeesTheTilesInFrontOfIt() throws {
        let actors = try CellStreamerNPCMovementTests.streamerWithWalker().actors
        let area = NavigationSearchArea(centre: SIMD3(100, 100, 0), radius: 80)
        let tiles = actors.npcSearchTiles(in: area)
        #expect(!tiles.isEmpty)
        let ahead = NavigationSearchEye(feet: SIMD3(33, 22, 0), facing: .pi / 4)
        let away = NavigationSearchEye(feet: SIMD3(33, 22, 0), facing: -.pi * 3 / 4)
        #expect(!actors.npcSeenTiles(of: tiles, by: ahead, within: 1536).isEmpty)
        #expect(actors.npcSeenTiles(of: tiles, by: away, within: 1536).isEmpty)
    }

    @Test func theGroundAndTheLinesOnItComeFromTheNavmesh() throws {
        let actors = try CellStreamerNPCMovementTests.streamerWithWalker().actors
        let ground = try #require(actors.npcGround(under: SIMD3(60, 30, 40)))
        #expect(simd_distance(ground, Self.near) < 1)
        #expect(actors.npcHasClearWalk(from: SIMD3(30, 30, 0), to: Self.far))
        #expect(!actors.npcHasClearWalk(from: SIMD3(30, 30, 0), to: SIMD3(-500, 30, 0)))
        let way = actors.npcStraightWay(from: SIMD3(60, 60, 0), to: Self.far, radius: 10)
        let blocked = actors.npcStraightWay(
            from: SIMD3(60, 60, 0), to: SIMD3(-500, 30, 0), radius: 10
        )
        #expect(way != blocked)
    }

    @Test func onlyAFightersWalkKeepsItsFaceOnAPoint() throws {
        let actors = try CellStreamerNPCMovementTests.streamerWithWalker().actors
        #expect(!actors.faceNPCWalk(of: Self.actor, on: Self.far))
        #expect(actors.moveActor(Self.actor, to: Self.near, isCombat: true) == .started)
        #expect(actors.faceNPCWalk(of: Self.actor, on: Self.far))
        #expect(actors.faceNPCWalk(of: Self.actor, on: nil))
    }
}
