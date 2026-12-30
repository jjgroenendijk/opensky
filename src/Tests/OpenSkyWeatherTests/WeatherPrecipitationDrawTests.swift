// The weather's `MNAM` link to its `SPGD` record, resolved into precipitation draws.
// Synthetic fixtures only.

import Foundation
import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import OpenSkyRenderCore
import OpenSkyWeather
import OpenSkyWorldInterface
import Testing

struct WeatherPrecipitationDrawTests {
    private static let plugin = "Rain.esp"

    /// Weather 0x100 links rain record 0x900; weather 0x200 has no link.
    private static func file() throws -> ESMFile {
        let rainData = ESMFixture.f32(675, 0, 0.35, 2, 0, 0, 0) + ESMFixture.u32(1, 1, 0)
            + ESMFixture.u32(5000) + ESMFixture.f32(2)
        let rain = ESMFixture.record("SPGD", formID: 0x900, data: ESMFixture.field(
            "EDID", ESMFixture.zstring("TestRain")
        ) + ESMFixture.field("DATA", rainData))
        let weathers = weather(formID: 0x100, precipitation: 0x900)
            + weather(formID: 0x200, precipitation: nil)
        let groups = ESMFixture.topGroup("WTHR", contents: weathers)
            + ESMFixture.topGroup("SPGD", contents: rain)
        return try ESMFile(data: ESMFixture.tes4() + groups)
    }

    private static func weather(formID: UInt32, precipitation: UInt32?) -> Data {
        var fields = ESMFixture.field("EDID", ESMFixture.zstring("WTHR\(formID)"))
            + ESMFixture.field("NAM0", Data(count: 17 * 16))
            + ESMFixture.field("FNAM", ESMFixture.f32(100, 2000, 400, 3000, 1, 1, 1, 1))
            + ESMFixture.field("DATA", Data(count: 19))
        if let precipitation {
            fields += ESMFixture.field("MNAM", ESMFixture.u32(precipitation))
        }
        return ESMFixture.record("WTHR", formID: formID, data: fields)
    }

    @Test func aSettledWeatherDrawsItsLinkedRecordWhole() throws {
        let file = try Self.file()
        let records = EffectRecordStore(plugins: [(name: Self.plugin, file: file)])
        let system = WeatherSystem(store: WeatherStore(file: file), worldspaceFormID: nil)
        system.forceWeather(FormID(0x100), transition: .instant)
        let draws = system.precipitationDraws(in: records, plugin: Self.plugin)
        #expect(draws.map(\.particles.source) == ["TestRain"])
        #expect(draws.first?.density == 2)

        system.forceWeather(FormID(0x200), transition: .instant)
        #expect(system.precipitationDraws(in: records, plugin: Self.plugin).isEmpty)
        #expect(system.leadingPrecipitation(in: records, plugin: Self.plugin) == nil)
    }

    /// The old weather's record aims the view while the new weather has none.
    @Test func theLeadingRecordSwitchesAtTheStartOfAChange() throws {
        let file = try Self.file()
        let records = EffectRecordStore(plugins: [(name: Self.plugin, file: file)])
        let system = WeatherSystem(store: WeatherStore(file: file), worldspaceFormID: nil)
        func leading() -> String? {
            system.leadingPrecipitation(in: records, plugin: Self.plugin)?.source
        }
        system.forceWeather(FormID(0x200), transition: .instant)
        #expect(leading() == nil)
        system.forceWeather(FormID(0x100), transition: .instant)
        #expect(leading() == "TestRain")
    }
}
