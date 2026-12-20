// A static-pathing walk: full collision, no new path, and no give-up
// (docs/skyrim/ai/static-pathing-patrols.md).

@testable import OpenSkyAIPackages
import OpenSkyFormatsESM
import OpenSkyNavigation
import OpenSkyPhysics
import OpenSkyWorldInterface
import simd
import Testing

extension NPCMovementRuntimeTests {
    /// A static-pathing walk reaches a patrol marker that floats above the ground.
    @Test
    func aStaticPathWalkReachesAFloatingMarker() throws {
        let marker = SIMD3<Float>(100, 0, 40)
        var start = Self.start(actor: actor, path: .straight(to: marker))
        start.followsStaticPath = true
        var runtime = NPCMovementRuntime()
        let started = runtime.start(start)
        #expect(started)

        for _ in 0 ..< 100 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.1, world: Self.world())
        }

        let readout = try #require(runtime.readouts().first)
        #expect(readout.state == .arrived)
    }

    /// A wall stops a static-pathing walk. It plans no new path and does not give up: it
    /// pushes on until the way is free (docs/skyrim/ai/static-pathing-patrols.md).
    @Test
    func aStaticPathWalkPushesAgainstAWallWithoutARepath() throws {
        var start = Self.start(actor: actor, path: .straight(to: SIMD3(100, 0, 0)))
        start.followsStaticPath = true
        var repaths = 0
        var runtime = NPCMovementRuntime()
        let started = runtime.start(start)
        #expect(started)

        let walled = Self.world(
            repath: { _ in
                repaths += 1
                return .miss(.disconnected)
            },
            collisionQuery: { _ in [Self.wall] }
        )
        for _ in 0 ..< 100 {
            runtime.advance(by: 0.1, world: walled)
        }

        let readout = try #require(runtime.readouts().first)
        #expect(readout.state == .moving)
        #expect(readout.feetPosition.x < 30)
        #expect(readout.repathCount == 0)
        #expect(repaths == 0)
        #expect(readout.lastStep?.hold == .shape(FormID(0x900)), "the readout names the wall")
    }

    /// A point of the curve high above the ground is passed on the ground below it.
    @Test
    func aStaticPathWalkPassesAPointHighAboveTheGround() throws {
        var start = Self.start(
            actor: actor, path: .through([SIMD3(60, 0, 400), SIMD3(120, 0, 0)])
        )
        start.followsStaticPath = true
        var runtime = NPCMovementRuntime()
        let started = runtime.start(start)
        #expect(started)

        for _ in 0 ..< 100 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.1, world: Self.world())
        }

        let readout = try #require(runtime.readouts().first)
        #expect(readout.state == .arrived)
    }

    /// A static walker that faces away from its way turns in place before it walks.
    @Test
    func aStaticWalkerFacingAwayTurnsBeforeItWalks() throws {
        var start = Self.start(actor: actor, path: .straight(to: SIMD3(-200, 0, 0)))
        start.followsStaticPath = true
        var runtime = NPCMovementRuntime()
        let started = runtime.start(start)
        #expect(started)

        runtime.advance(by: 0.05, world: Self.world())
        let turning = try #require(runtime.readouts().first)
        #expect(simd_length(SIMD2(turning.feetPosition.x, turning.feetPosition.y)) < 0.01)

        for _ in 0 ..< 100 where runtime.activeMoverCount > 0 {
            runtime.advance(by: 0.1, world: Self.world())
        }
        let readout = try #require(runtime.readouts().first)
        #expect(readout.state == .arrived)
    }
}
