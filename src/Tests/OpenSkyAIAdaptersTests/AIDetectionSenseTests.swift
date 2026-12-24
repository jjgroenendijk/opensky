// What the sense adapters read of the player and of an NPC for detection.

import OpenSkyActorsInterface
import OpenSkyAIAdapters
import OpenSkyCombatInterface
import OpenSkyEngineTesting
import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import OpenSkySessionTesting
import simd
import Testing

@MainActor
struct AIDetectionSenseTests {
    private let host = AIHost()
    private let adapter: AIWorldAdapter
    private let session = FakeGameSessionPort()

    init() {
        adapter = AIWorldAdapter(game: host, stage: nil)
        session.locomotion.walkRunSpeeds = (walk: 80, run: 370)
        host.gameSession = session
    }

    private func player(_ gait: String, speed: Float) throws -> PerceptionTarget {
        session.locomotion.status.gaitValue = NamedGait.gait(gait)
        session.locomotion.status.horizontalVelocity = SIMD2(0, speed)
        return try #require(adapter.perceptionWorlds.perceptionTargets().first)
    }

    /// 82.5% of the way from walk to run is a run, sneaking or not. Below 5 units a second
    /// the player stands still.
    @Test func theSpeedOfThePlayerSaysWhetherItMovesAndRuns() throws {
        #expect(try player("walk", speed: 4.9).gait == nil)
        #expect(try player("walk", speed: 5).gait.map { "\($0)" } == "walk")
        #expect(try player("run", speed: 300).gait.map { "\($0)" } == "walk")
        #expect(try player("run", speed: 320).gait.map { "\($0)" } == "run")
        #expect(try player("sprint", speed: 500).gait.map { "\($0)" } == "sprint")
        #expect(try player("swim", speed: 370).gait.map { "\($0)" } == "swim")
        let slow = try player("sneak", speed: 80)
        #expect(slow.gait.map { "\($0)" } == "sneak")
        #expect(slow.isSneaking)
        let fast = try player("sneak", speed: 370)
        #expect(fast.gait.map { "\($0)" } == "run")
        #expect(fast.isSneaking)
    }
}
