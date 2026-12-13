// Without a world, the region sound gate reads clear weather and passes every condition.

import OpenSkyFormatsESM
@testable import OpenSkyWorld
import OpenSkyWorldFixtures
import Testing

@MainActor
struct AudioRegionSoundGateTests {
    @Test func withoutAWorldTheGateReadsClearWeatherAndPassesConditions() throws {
        let engine = try WorldAudioDirectorFixture.makeRunningEngine()
        let director = WorldAudioDirectorFixture.makeDirector(engine: engine, soundStore: nil)
        AudioCoordinator.RegionSoundGate.gate(director, world: nil)
        #expect(director.regionGates.currentWeather() == .none)
        #expect(director.regionGates.soundConditionsPass([]))
    }
}

extension AudioRegionSoundGateTests {
    @Test func withoutAcousticSpaceRecordsNoBaseIsAnAcousticSpace() throws {
        let engine = try WorldAudioDirectorFixture.makeRunningEngine()
        let director = WorldAudioDirectorFixture.makeDirector(engine: engine, soundStore: nil)
        #expect(!director.isAcousticSpace(0x100))
    }
}
