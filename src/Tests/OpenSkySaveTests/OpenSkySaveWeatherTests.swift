// WTHR chunk: the weather of a save survives a round trip
// (docs/opensky/formats/save-world-chunks.md#wthr-weather).

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
@testable import OpenSkySave
import OpenSkySaveFixtures
import OpenSkySaveInterface
import OpenSkyWorldState
import Testing

struct OpenSkySaveWeatherTests {
    private static func key(_ id: UInt32) -> ReferenceKey {
        .plugin(name: "skyrim.esm", objectID: id)
    }

    private static func encode(_ weather: SavedWeather<ReferenceKey>?) -> Data {
        OpenSkySaveEncoder.encode(
            snapshot: .empty, fingerprint: OpenSkySaveFixture.fingerprint,
            metadata: OpenSkySaveFixture.metadata, weather: weather
        )
    }

    @Test func aWeatherSurvivesARoundTrip() throws {
        var weather = SavedWeather(
            weather: Self.key(1), age: 2.5, progress: 0.25, isAccelerated: true
        )
        #expect(try OpenSkySaveDecoder.decode(Self.encode(weather)).weather == weather)
        weather.previous = Self.key(2)
        weather.chosen = Self.key(3)
        weather.override = Self.key(4)
        weather.region = Self.key(5)
        weather.worldspace = Self.key(6)
        #expect(try OpenSkySaveDecoder.decode(Self.encode(weather)).weather == weather)
    }

    @Test func anAbsentChunkMeansNoWeather() throws {
        #expect(try OpenSkySaveDecoder.decode(Self.encode(nil)).weather == nil)
    }

    @Test func anAgeThatIsNotANumberIsRejected() {
        let weather = SavedWeather(
            weather: Self.key(1), age: .nan, progress: 1, isAccelerated: false
        )
        #expect(throws: OpenSkySaveError.self) {
            try OpenSkySaveDecoder.decode(Self.encode(weather))
        }
    }
}
