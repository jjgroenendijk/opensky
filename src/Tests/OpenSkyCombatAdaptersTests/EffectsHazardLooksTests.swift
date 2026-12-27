// Each frame the live hazards go to the effects, and their sounds start and stop.

import Foundation
@testable import OpenSkyCombatAdapters
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkySessionTesting
import simd
import Testing

@MainActor
struct EffectsHazardLooksTests {
    private let host = CombatHost()
    private let director = FakeWorldAudioSoundDirectorPort()
    private static let look = HazardLook(
        model: "fire.nif", sound: .plugin(name: "base.esm", objectID: 0x40)
    )

    private func hazard(_ number: UInt64) -> ActiveHazard {
        let spec = HazardSpec(
            hazard: .generated(1), name: "Fire", spell: nil, radius: 10, lifetime: 5,
            targetInterval: 1
        )
        return ActiveHazard(
            id: .generated(number), spec: spec, position: SIMD3(1, 2, 3), source: .spawned
        )
    }

    @Test func theLookIsReadOnceAndTheSoundsFollowTheChanges() throws {
        let file = try ESMFile(data: ESMFixture.tes4())
        host.fakeEffects.recordsValue = EffectRecordStore(plugins: [(name: "base.esm", file: file)])
        let session = FakeGameSessionPort()
        session.audio.soundDirector = director
        host.gameSession = session
        let runtime = FakeHazardRuntimePort()
        runtime.active = [.generated(2): hazard(2), .generated(3): hazard(3)]
        host.fakeHazards.runtime = runtime
        host.fakeHazardWorld.hazardLookResult = Self.look
        let shown = [2, 3].map { ShownHazard(hazard($0), look: Self.look) }
        var changes = HazardLookChanges()
        changes.started = [shown[0]]
        changes.stopped = [shown[1]]
        changes.ended = [shown[1].id]
        host.fakeEffects.showHazardsResult = changes

        EffectsHazardLooksAdapter(game: host, state: EffectsPartState()).step(0.25)

        #expect(host.fakeEffects.showHazardsCalls.map(\.hazards) == [shown])
        #expect(host.fakeEffects.showHazardsCalls.map(\.seconds) == [0.25])
        #expect(host.fakeHazardWorld.hazardLookCalls == [.generated(1)])
        #expect(host.fakeHazards.removeCalls == [.generated(3)])
        #expect(director.playSoundCalls.map(\.source) == [.generated(2)])
        #expect(director.playSoundCalls.map(\.position) == [SIMD3(1, 2, 3)])
        #expect(director.stopSoundCalls.map(\.source) == [.generated(3)])
    }
}
