// A region named by `XEMI` lights its references with its weather's `Effect Lighting`
// colour, which follows the time of day.

import Foundation
@testable import OpenSkyFormatsESM
@testable import OpenSkyFormatsTesting
@testable import OpenSkyGameData
@testable import OpenSkyWeather
import simd
import Testing

@MainActor
struct RegionEmittanceTests {
    private static let glowRegion: UInt32 = 0x400
    private static let darkWeather: UInt32 = 0x100
    private static let glowWeather: UInt32 = 0x200

    @Test func theColourFollowsTheHour() throws {
        let system = try WeatherSystem(store: Self.store(darkChance: 0), worldspaceFormID: nil)
        let noon = system.regionEmittance(for: [Self.glowRegion], hour: 12)
        let midnight = system.regionEmittance(for: [Self.glowRegion], hour: 0)
        #expect(noon[Self.glowRegion] == SIMD3(repeating: 0))
        let night = try #require(midnight[Self.glowRegion])
        #expect(simd_reduce_max(abs(night - SIMD3(1, 128 / 255, 0))) < 1e-5)
    }

    @Test func anUnknownRegionGivesNoColour() throws {
        let system = try WeatherSystem(store: Self.store(), worldspaceFormID: nil)
        #expect(system.regionEmittance(for: [0x999], hour: 0).isEmpty)
        // No weather fades out, so a region light keeps its full colour.
        #expect(system.emittanceTransition == 1)
    }

    @Test func aRegionRollsOnceAndAgainWithTheActiveWeather() throws {
        let region = try #require(Self.store().region(FormID(Self.glowRegion)))
        let (dark, glow) = (FormID(Self.darkWeather), FormID(Self.glowWeather))
        var weathers = RegionWeathers(active: dark)
        func roll(_ active: FormID) -> FormID {
            weathers.weather(of: region, active: active, globals: nil)
        }
        let first = roll(dark)
        #expect([dark, glow].contains(first))
        #expect(roll(dark) == first)
        #expect(roll(glow) == glow)
        #expect(roll(dark) == dark)
        // A weather outside the list makes the region roll by its chances, 20 and 80.
        let rolls = (UInt32(0) ..< 400).map { roll(FormID(0x700 + $0 % 2)) }
        #expect(rolls.allSatisfy { $0 == dark || $0 == glow })
        #expect((280 ... 360).contains(rolls.count { $0 == glow }))
    }

    @Test func aListWithoutAChanceGivesTheDefaultWeather() throws {
        let store = try Self.store(darkChance: 0, glowChance: 0)
        let region = try #require(store.region(FormID(Self.glowRegion)))
        var weathers = RegionWeathers(active: nil)
        let weather = weathers.weather(of: region, active: nil, globals: nil)
        #expect(weather == FormID(0x15E))
    }

    // MARK: - Fixtures

    private static func store(
        darkChance: UInt32 = 20, glowChance: UInt32 = 80
    ) throws -> WeatherStore {
        let plugin = ESMFixture.tes4()
            + ESMFixture.topGroup(
                "WTHR",
                contents: weather(darkWeather, night: [0, 0, 0])
                    + weather(glowWeather, night: [0xFF, 0x80, 0])
            )
            + ESMFixture.topGroup("REGN", contents: region(darkChance, glowChance))
        return try WeatherStore(file: ESMFile(data: plugin))
    }

    /// NAM0 with only the `Effect Lighting` layer set: black by day, `night` at night.
    private static func weather(_ formID: UInt32, night: [UInt8]) -> Data {
        var nam0 = Data()
        for index in 0 ..< 17 {
            nam0.append(Data(count: 12))
            nam0.append(contentsOf: index == 9 ? night + [0] : [0, 0, 0, 0])
        }
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("WTHR\(formID)"))
            + ESMFixture.field("NAM0", nam0)
        return ESMFixture.record("WTHR", formID: formID, data: fields)
    }

    private static func region(_ darkChance: UInt32, _ glowChance: UInt32) -> Data {
        var rdwt = Data()
        for (weather, chance) in [(darkWeather, darkChance), (glowWeather, glowChance)] as [(
            UInt32,
            UInt32
        )] {
            rdwt.appendUInt32(weather)
            rdwt.appendUInt32(chance)
            rdwt.appendUInt32(0)
        }
        var rdat = Data()
        rdat.appendUInt32(3) // weather area
        rdat.append(contentsOf: [0, 0, 0, 0]) // flags, priority, padding
        let fields = ESMFixture.field("EDID", ESMFixture.zstring("FXLightRegionTest"))
            + ESMFixture.field("RDAT", rdat)
            + ESMFixture.field("RDWT", rdwt)
        return ESMFixture.record("REGN", formID: glowRegion, data: fields)
    }
}
