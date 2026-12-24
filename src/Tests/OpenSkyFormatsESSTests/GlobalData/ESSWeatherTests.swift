// The weather table: 63 fixed bytes, then the effects, each with an animation state of any
// length (docs/skyrim/formats/ess.md#weather-table).

import Foundation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESS
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import Testing

@Suite(.tags(.parser))
struct ESSWeatherTests {
    private static func fixed(effects: UInt8, state: UInt32 = 0x20) -> Data {
        ESSBytes.build { writer in
            for value: UInt32 in 1 ... 6 {
                ESSBytes.refID(kind: 1, value: value, into: &writer)
            }
            writer.writeFloat32(13.25)
            writer.writeFloat32(12)
            writer.writeFloat32(0.5)
            writer.writeUInt32(state)
            writer.write(Data(count: 28))
            writer.writeUInt8(effects)
        }
    }

    private static func effect(age: Float, art: UInt32, kind: UInt8 = 0, state: Int) -> Data {
        ESSBytes.build { writer in
            writer.writeFloat32(.greatestFiniteMagnitude)
            writer.writeFloat32(age)
            writer.writeUInt8(0)
            writer.writeUInt32(9)
            writer.writeUInt8(0)
            ESSBytes.refID(kind: 1, value: 0x14, into: &writer)
            writer.writeUInt8(kind)
            ESSBytes.refID(kind: 1, value: art, into: &writer)
            ESSBytes.vsval(UInt32(state), into: &writer)
            writer.write(Data(count: state))
            writer.writeUInt32(1)
        }
    }

    private static func form(_ value: UInt32) -> ESSRefID {
        ESSRefID(kind: .default, value: value)
    }

    @Test func theFixedPartNamesEveryForm() throws {
        let data = Self.fixed(effects: 0, state: 0x28)
        #expect(data.count == 63)
        let weather = try ESSWeather.decode(data)
        #expect(weather.climate == Self.form(1))
        #expect(weather.weather == Self.form(2))
        #expect(weather.previousWeather == Self.form(3))
        #expect(weather.chosenWeather == Self.form(4))
        #expect(weather.overrideWeather == Self.form(5))
        #expect(weather.region == Self.form(6))
        #expect(weather.currentHour == 13.25 && weather.startHour == 12)
        #expect(weather.transition == 0.5 && weather.isAccelerated)
        #expect(weather.effects.isEmpty)
    }

    /// The size of the animation state stands in front of it, so the old effect is found.
    @Test func bothEffectsAreReadToTheEnd() throws {
        let running = Self.effect(age: 46.6, art: 0x89419, state: 194)
        let old = Self.effect(age: 3, art: 0x900, state: 0)
        let both = try ESSWeather.decode(Self.fixed(effects: 3) + running + old)
        #expect(both.effects == [
            ESSWeatherEffect(age: 46.6, art: Self.form(0x89419)),
            ESSWeatherEffect(age: 3, art: Self.form(0x900))
        ])
        let one = try ESSWeather.decode(Self.fixed(effects: 2) + old)
        #expect(one.effects.map(\.age) == [3])
        #expect(!one.isAccelerated)
    }

    @Test func aCutOrStrangeEffectIsAnError() {
        let running = Self.effect(age: 1, art: 2, state: 194)
        #expect(throws: ESSError.self) {
            try ESSWeather.decode(Self.fixed(effects: 1) + running.dropLast(60))
        }
        #expect(throws: ESSError.invalidValue(context: "weather effect kind 1")) {
            try ESSWeather.decode(
                Self.fixed(effects: 1) + Self.effect(age: 1, art: 2, kind: 1, state: 0)
            )
        }
    }

    @Test func aWrittenTableReadsBack() throws {
        var weather = ESSWeather(currentHour: 8)
        #expect(weather.startHour == 8 && weather.transition == 1)
        weather.climate = Self.form(1)
        weather.weather = Self.form(2)
        weather.previousWeather = Self.form(3)
        weather.chosenWeather = Self.form(4)
        weather.overrideWeather = Self.form(5)
        weather.region = Self.form(6)
        weather.startHour = 7.5
        weather.transition = 0.25
        weather.isAccelerated = true
        let table = try weather.table()
        #expect(table.data.count == 63)
        #expect(try ESSWeather.decode(table.data) == weather)
    }
}
