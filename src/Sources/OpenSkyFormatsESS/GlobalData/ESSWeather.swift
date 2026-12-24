// The weather table of a save (docs/skyrim/formats/ess.md#weather-table).

import Foundation

nonisolated public struct ESSWeather: Equatable, Sendable {
    static let null = ESSRefID(raw: 0)
    /// The sky state bit that every save of the game has.
    static let moonUpdateBit: UInt32 = 0x20
    /// The sky state bit of a transition that a script sped up.
    static let fasterBit: UInt32 = 0x08

    public var climate = Self.null
    public var weather = Self.null
    /// Null outside a transition.
    public var previousWeather = Self.null
    /// The weather that the place picked, or that a script set without the override.
    public var chosenWeather = Self.null
    public var overrideWeather = Self.null
    /// A `REGN`.
    public var region = Self.null
    /// The in-game hour.
    public var currentHour: Float
    /// The hour at which `weather` started.
    public var startHour: Float
    /// How far the transition to `weather` has gone, 0 to 1.
    public var transition: Float = 1
    public var isAccelerated = false
    /// The running and the old effect, those that the save holds.
    public internal(set) var effects: [ESSWeatherEffect] = []

    public init(currentHour: Float) {
        self.currentHour = currentHour
        startHour = currentHour
    }

    static func decode(_ data: Data) throws(ESSError) -> Self {
        var reader = ESSReader(data)
        var refs: [ESSRefID] = []
        for name in ["climate", "weather", "previous", "chosen", "override", "region"] {
            try refs.append(reader.refID("weather table \(name)"))
        }
        var result = try Self(currentHour: reader.float32("weather hour"))
        result.climate = refs[0]
        result.weather = refs[1]
        result.previousWeather = refs[2]
        result.chosenWeather = refs[3]
        result.overrideWeather = refs[4]
        result.region = refs[5]
        result.startHour = try reader.float32("weather start")
        result.transition = try reader.float32("weather transition")
        result.isAccelerated = try reader.uint32("sky state") & fasterBit != 0
        // The speed-up progress, four unknown floats, the fog power, and the sky mode.
        try reader.skip(7 * 4, "sky values")
        let held = try reader.uint8("weather effects")
        for bit: UInt8 in [1, 2] where held & bit != 0 {
            try result.effects.append(ESSWeatherEffect.decode(&reader))
        }
        return result
    }

    /// The fixed part, with no effects.
    public func table() throws(ESSError) -> ESSGlobalData {
        try ESSGlobalData(type: .weather) { writer in
            for ref in [
                climate, weather, previousWeather, chosenWeather, overrideWeather, region
            ] {
                writer.refID(ref)
            }
            for value in [currentHour, startHour, transition] {
                writer.float32(value)
            }
            writer.uint32(Self.moonUpdateBit | (isAccelerated ? Self.fasterBit : 0))
            writer.bytes(Data(count: 7 * 4))
            writer.uint8(0)
        }
    }
}

/// One effect of the weather table. The load of a save starts the weather's effect again, so
/// only what names it is kept.
nonisolated public struct ESSWeatherEffect: Equatable, Sendable {
    /// Seconds since the effect started.
    public let age: Float
    /// The `ARTO` that plays.
    public let art: ESSRefID

    static func decode(_ reader: inout ESSReader) throws(ESSError) -> Self {
        _ = try reader.float32("effect life")
        let age = try reader.float32("effect age")
        _ = try reader.uint8("effect start flag")
        _ = try reader.uint32("effect number")
        _ = try reader.uint8("effect end flag")
        _ = try reader.refID("effect target")
        let kind = try reader.uint8("effect kind")
        guard kind == 0 else {
            throw ESSError.invalidValue(context: "weather effect kind \(kind)")
        }
        let art = try reader.refID("effect art")
        try reader.skip(Int(reader.vsval("effect animation size")), "effect animation")
        _ = try reader.uint32("effect state")
        return Self(age: age, art: art)
    }
}
