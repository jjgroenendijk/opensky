// An NPC under water loses breath and swims up at the documented point; an actor that comes
// up after 4 s or more gasps (docs/skyrim/world/walk-mode.md#other-water-reactions).

import Foundation
@testable import OpenSkyActorAdapters
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyPhysics
import OpenSkySessionInterface
import OpenSkySessionTesting
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct ActorWaterReactionsTests {
    private let host = ActorHost()
    private static let swimmer = ReferenceKey.generated(7)
    private var states: [ReferenceKey: ActorWaterBreath] = [:]

    private var hasAIProcess = true
    private static let readout = PackageActorReadout(
        actor: swimmer, actorBase: FormID(0x700), currentPackage: nil, editorID: nil,
        schedule: nil, procedure: nil, lastEvaluationGameSeconds: nil
    )

    private static let actor = CombatActorObservation(key: swimmer, feet: .zero, isDead: false)

    private mutating func step(seconds: Float = 1, playerUnderWater: Bool = false) {
        let frame = ActorWaterFrame(
            delta: seconds, breathSeconds: 20, swimSpeed: 100, playerUnderWater: playerUnderWater
        )
        host.fakeStreamer.actors.moveActorResult = .started
        host.fakePackages.readoutResult = hasAIProcess ? Self.readout : nil
        ActorWaterReactionsStep(game: host)
            .advance(frame, actors: [Self.actor], states: &states, holder: { _ in nil })
    }

    private var moves: [ActorMoveRequest] {
        host.fakeStreamer.actors.moveActorCalls
    }

    @Test mutating func anNPCSwimsUpWhenItsBreathFallsBelowTheThreshold() {
        // 500 units deep at 100 a second: 1.5 x 5 + 1 = 8.5 s.
        host.fakeStreamer.collision.waterResult = WaterReading(surface: 500)
        for _ in 0 ..< 11 {
            step()
        }
        #expect(states[Self.swimmer]?.remainingSeconds == 9)
        #expect(moves.isEmpty)
        step()
        #expect(states[Self.swimmer]?.isSurfacing == true)
        #expect(moves.map(\.point) == [SIMD3(0, 0, 525)])
        #expect(moves.first?.gait == .swim)
    }

    /// 500 units deep at the race's 50 units a second: 1.5 x 10 + 1 = 16 s.
    @Test mutating func theThresholdUsesTheRacesSwimSpeed() throws {
        let records = FakeActorRecords()
        let speeds = [Float](repeating: 50, count: 11)
            .reduce(into: Data()) { $0.appendFloat32($1) }
        let type = ESMFixture.record(
            "MOVT", formID: 0x100, data: ESMFixture.field("SPED", speeds)
        )
        records.movementTypes = try MovementTypeStore(plugins: [("Test.esm", ESMFile(
            data: ESMFixture.tes4(masters: []) + ESMFixture.topGroup("MOVT", contents: type)
        ))])
        host.actorRecords = records
        host.fakeEffectsWorld.raceResult = try Race(
            record: ESMFixture.parseRecord(ESMFixture.record(
                "RACE", formID: 0x200,
                data: ESMFixture.field("DATA", Data(count: 128))
                    + ESMFixture.field("SWMV", ESMFixture.u32(0x100))
            )),
            localized: false
        )
        host.fakeStreamer.collision.waterResult = WaterReading(surface: 500)
        for _ in 0 ..< 4 {
            step()
        }
        #expect(moves.isEmpty)
        step()
        #expect(moves.count == 1)
    }

    @Test mutating func anActorWithoutAnAIProcessKeepsNoBreath() {
        hasAIProcess = false
        host.fakeStreamer.collision.waterResult = WaterReading(surface: 500)
        for _ in 0 ..< 15 {
            step()
        }
        #expect(states[Self.swimmer] == nil)
        #expect(moves.isEmpty)
    }

    @Test mutating func comingUpAfterFourSecondsGaspsAndRefillsTheBreath() {
        host.fakeStreamer.collision.waterResult = WaterReading(surface: 500)
        for _ in 0 ..< 4 {
            step()
        }
        host.fakeStreamer.collision.waterResult = nil
        step()
        let calls = host.fakeStoryWorld.sayTopicCalls
        #expect(calls.map(\.subtype) == ["LWBS"])
        #expect(calls.map(\.speaker) == [Self.swimmer])
        #expect(calls.map(\.lookAt) == [.player])
        #expect(states[Self.swimmer] == nil)
    }

    @Test mutating func aShortDiveOrASpeakingActorSaysNothing() {
        host.fakeStreamer.collision.waterResult = WaterReading(surface: 500)
        step(seconds: 3.5)
        host.fakeStreamer.collision.waterResult = nil
        step()
        host.fakeAudio.isSpeakingResult = true
        step(seconds: 5, playerUnderWater: true)
        step()
        #expect(host.fakeStoryWorld.sayTopicCalls.isEmpty)
    }

    @Test mutating func thePlayerGaspsButNeverSwimsUp() {
        step(seconds: 30, playerUnderWater: true)
        step()
        #expect(host.fakeStoryWorld.sayTopicCalls.map(\.speaker) == [.player])
        #expect(host.fakeStoryWorld.sayTopicCalls.map(\.lookAt) == [nil])
        #expect(moves.isEmpty)
    }
}
