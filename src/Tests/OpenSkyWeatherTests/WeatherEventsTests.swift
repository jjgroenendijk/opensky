// A weather's sky statics, sounds, and visual effect read from its record
// (docs/skyrim/sky/weather-events.md).

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
import OpenSkyRenderCore
@testable import OpenSkyWeather
import OpenSkyWorldInterface
import simd
import Testing

@MainActor
struct WeatherEventsTests {
    private static let cloudy: UInt32 = 0x100
    private static let clear: UInt32 = 0x200
    private static let cloud = FormID(0x900)
    private static let effect = FormID(0x950)
    private static let rain = FormID(0x960)

    @Test func aSkyStaticShowsOnlyWhileItsWeatherListsIt() throws {
        let system = try WeatherSystem(store: Self.store(), worldspaceFormID: nil)
        system.forceWeather(FormID(Self.cloudy), transition: .instant)
        #expect(system.skyStaticFade(of: Self.cloud) == 1)
        #expect(system.skyStaticFade(of: FormID(0x901)) == 0)
        system.forceWeather(FormID(Self.clear), transition: .instant)
        #expect(system.skyStaticFade(of: Self.cloud) == 0)
        system.forceWeather(FormID(Self.cloudy), transition: .timed)
        #expect(system.outgoingWeatherID == FormID(Self.clear))
        #expect(system.skyStaticFade(of: Self.cloud) == system.transitionFraction)
    }

    /// Component 13 is black by day and orange at night.
    @Test func theSkyStaticsColourFollowsTheHour() throws {
        let system = try WeatherSystem(store: Self.store(), worldspaceFormID: nil)
        system.forceWeather(FormID(Self.cloudy), transition: .instant)
        let key = RegionEmittance.skyStaticsKey
        let night = try #require(system.regionEmittance(for: [key], hour: 0)[key])
        #expect(simd_reduce_max(abs(night - SIMD3(1, 128 / 255, 0))) < 1e-5)
        #expect(system.regionEmittance(for: [key], hour: 12)[key] == SIMD3(repeating: 0))
    }

    @Test func aWeatherWithoutTheColourGivesNone() throws {
        let system = try WeatherSystem(store: Self.store(), worldspaceFormID: nil)
        system.forceWeather(FormID(Self.clear), transition: .instant)
        let key = RegionEmittance.skyStaticsKey
        #expect(system.regionEmittance(for: [key], hour: 0)[key] == nil)
    }

    /// `DATA` bytes 15 and 16 are 51 and 204: the effect starts at 0.2 and stops at 0.8.
    @Test func theVisualEffectFollowsItsDataBytes() throws {
        let store = try Self.store()
        let cloudy = try #require(store.weather(FormID(Self.cloudy)))
        let clear = try #require(store.weather(FormID(Self.clear)))
        #expect(WeatherEffectPlan.wanted(new: cloudy, old: clear, progress: 0.1, fullSky: true)
            .isEmpty)
        #expect(WeatherEffectPlan.wanted(new: cloudy, old: clear, progress: 0.5, fullSky: true)
            == [Self.effect])
        #expect(WeatherEffectPlan.wanted(new: clear, old: cloudy, progress: 0.5, fullSky: true)
            == [Self.effect])
        #expect(WeatherEffectPlan.wanted(new: clear, old: cloudy, progress: 0.9, fullSky: true)
            .isEmpty)
        #expect(WeatherEffectPlan.wanted(new: cloudy, old: nil, progress: 1, fullSky: false)
            .isEmpty)
    }

    @Test func aWeatherGivesItsSoundsToTheMix() throws {
        let cloudy = try #require(Self.store().weather(FormID(Self.cloudy)))
        let side = WeatherSoundSide(cloudy)
        #expect(side.sounds.map(\.sound) == [Self.rain])
        let levels = WeatherSoundMix.levels(new: side, old: nil, progress: 1)
        #expect(levels.map(\.sound) == [Self.rain])
    }

    @Test func aResetFlashIsDark() {
        var flash = LightningFlash()
        flash.strike()
        #expect(flash.strength == 1)
        flash.reset()
        #expect(flash.strength == 0)
        #expect(flash.lit(SIMD3(0.2, 0.2, 0.2), factor: 1, cap: .one) == SIMD3(0.2, 0.2, 0.2))
    }

    // MARK: - Fixtures

    private static func store() throws -> WeatherStore {
        let plugin = ESMFixture.tes4()
            + ESMFixture.topGroup(
                "WTHR",
                contents: weather(cloudy, night: [0xFF, 0x80, 0], listsSkyStuff: true)
                    + weather(clear, night: nil, listsSkyStuff: false)
            )
        return try WeatherStore(file: ESMFile(data: plugin))
    }

    private static func weather(_ formID: UInt32, night: [UInt8]?, listsSkyStuff: Bool) -> Data {
        var nam0 = Data()
        for index in 0 ..< 17 {
            nam0.append(Data(count: 12))
            nam0.append(contentsOf: index == 13 ? (night ?? [0, 0, 0]) + [0] : [0, 0, 0, 0])
        }
        var dataField = Data(count: 19)
        dataField[15] = 51
        dataField[16] = 204
        var fields = ESMFixture.field("EDID", ESMFixture.zstring("WTHR\(formID)"))
            + ESMFixture.field("DATA", dataField)
        if night != nil {
            fields += ESMFixture.field("NAM0", nam0)
        }
        if listsSkyStuff {
            var sound = Data()
            sound.appendUInt32(rain.rawValue)
            sound.appendUInt32(1)
            var tnam = Data()
            tnam.appendUInt32(cloud.rawValue)
            var nnam = Data()
            nnam.appendUInt32(effect.rawValue)
            fields += ESMFixture.field("NNAM", nnam) + ESMFixture.field("SNAM", sound)
                + ESMFixture.field("TNAM", tnam)
        }
        return ESMFixture.record("WTHR", formID: formID, data: fields)
    }
}
