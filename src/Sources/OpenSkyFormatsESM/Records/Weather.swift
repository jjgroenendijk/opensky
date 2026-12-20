// WTHR decoded into what the sky needs: NAM0 color layers, FNAM fog, DATA
// wind, precipitation and lightning, and the four DALC ambient keyframes
// (Sunrise, Day, Sunset, Night). `WeatherSky` holds clouds, sounds and links.
// Layout: docs/skyrim/formats/weather.md.

import Foundation
public import OpenSkyFormatsCore
import simd

nonisolated public struct Weather: Sendable {
    /// One NAM0 color layer: same RGB tint at each time of day. Values 0-1
    /// (source is RGBX bytes; the X pad byte is dropped, like WaterType).
    public struct Colors: Equatable, Sendable {
        public let sunrise: SIMD3<Float>
        public let day: SIMD3<Float>
        public let sunset: SIMD3<Float>
        public let night: SIMD3<Float>
    }

    /// NAM0 component index -> meaning. Order per UESP/xEdit wbWeatherColors.
    /// skyrim.esm omits trailing entries, so a record may carry only the first
    /// 13 or 14 of these; count derives from data size (16 bytes each).
    public enum Component: Int, CaseIterable, Sendable {
        case skyUpper = 0
        case fogNear = 1
        case unknownCloudLayer = 2 // ignored; overwritten by PNAM in-game
        case ambient = 3
        case sunlight = 4
        case sun = 5
        case stars = 6
        case skyLower = 7
        case horizon = 8
        case effectLighting = 9
        case cloudLODDiffuse = 10
        case cloudLODAmbient = 11
        case fogFar = 12
        case skyStatics = 13
        case waterMultiplier = 14
        case sunGlare = 15
        case moonGlare = 16
    }

    /// FNAM fog distances. Pow/max are nil for the legacy 16-byte (4-float)
    /// variant that carries only the near/far pairs.
    public struct FogDistances: Equatable, Sendable {
        public let dayNear: Float
        public let dayFar: Float
        public let nightNear: Float
        public let nightFar: Float
        public let dayPow: Float?
        public let nightPow: Float?
        public let dayMax: Float?
        public let nightMax: Float?
    }

    /// Weather classification, derived from the DATA flags low nibble. At most
    /// one bit is set; absent -> none. Raw flags kept in `WeatherData.flags`.
    public enum Precipitation: Equatable, Sendable {
        case none
        case pleasant
        case cloudy
        case rainy
        case snow
    }

    /// DATA block. uint8 fields the CK shows as floats are pre-scaled here;
    /// see per-field ranges. thunderFrequency kept raw (255 = low, 15 = high).
    public struct WeatherData: Equatable, Sendable {
        public let windSpeed: Float // 0-1
        public let transDelta: Float // 0-1
        public let sunGlare: Float // 0-1
        let sunDamage: Float // 0-1
        public let precipitationBeginFadeIn: Float // 0-1
        public let precipitationEndFadeOut: Float // 0-1
        public let thunderBeginFadeIn: Float // 0-1
        public let thunderEndFadeOut: Float // 0-1
        public let thunderFrequency: UInt8 // raw: 255 low .. 15 high
        public let flags: UInt8 // raw classification/effect bitfield
        public let lightningColor: SIMD3<Float> // 0-1 RGB
        public let windDirection: Float // degrees, 0-360
        public let windDirectionRange: Float // degrees, 0-180
        /// Bytes 15 and 16 / 255: the transition progress at which `NNAM` starts and stops.
        public var visualEffectBegin: Float = 0
        public var visualEffectEnd: Float = 0

        /// Classification from the low-nibble flag bits (UESP: at most one set).
        public var precipitation: Precipitation {
            if flags & 0x01 != 0 {
                return .pleasant
            }
            if flags & 0x02 != 0 {
                return .cloudy
            }
            if flags & 0x04 != 0 {
                return .rainy
            }
            if flags & 0x08 != 0 {
                return .snow
            }
            return .none
        }
    }

    /// One DALC keyframe: the six-axis directional ambient plus the ambient
    /// specular color and the trailing float xEdit labels "Scale". Colors are 0-1.
    /// The 24-byte layout has no specular and no scale, so both are nil.
    public struct DirectionalAmbient: Equatable, Sendable {
        public let colors: DirectionalAmbientColors
        let specular: SIMD3<Float>?
        let scale: Float?
    }

    /// The four DALC keyframes a WTHR carries, one per time of day. Record
    /// order is Sunrise, Day, Sunset, Night (xEdit wbDefinitionsTES5 WTHR).
    public struct DirectionalAmbientKeyframes: Equatable, Sendable {
        public let sunrise: DirectionalAmbient
        public let day: DirectionalAmbient
        public let sunset: DirectionalAmbient
        public let night: DirectionalAmbient
    }

    public let formID: FormID
    public let editorID: String?
    /// The record header's form version; below 36 the water multiplier is white.
    public let formVersion: UInt16
    /// NAM0 layers indexed by `Component.rawValue`. nil when NAM0 absent or an
    /// unrecognised (non-16-multiple) size. May be shorter than Component.count.
    public let colors: [Colors]?
    /// FNAM fog distances. nil when absent or an unrecognised size.
    public let fog: FogDistances?
    /// DATA block. nil when absent or not 17 or 19 bytes.
    public let data: WeatherData?
    /// DALC directional ambient keyframes. nil when the record carries fewer
    /// than four DALC subrecords of 24 or 32 bytes (skipped rather than guessed).
    public let directionalAmbient: DirectionalAmbientKeyframes?

    /// Clouds, sounds, sky statics and the linked forms.
    public let sky: WeatherSky
    public let skipped: FieldTally

    public init(record: ESMRecord) throws {
        var fields = try RecordFields(record: record, type: "WTHR")
        formID = fields.formID
        formVersion = fields.formVersion
        editorID = fields.editorID()
        colors = Self.sized(&fields, "NAM0", Self.readColorLayers)
        fog = Self.sized(&fields, "FNAM", Self.readFog)
        data = Self.sized(&fields, "DATA", Self.readData)
        // DALC fields stream in Sunrise/Day/Sunset/Night order.
        let frames = fields.readAll("DALC") { try Self.readDirectionalAmbient(&$0) }
        if frames.contains(where: { $0 == nil }) {
            fields.note(.mismatch("WTHR DALC shorter than 24 bytes"))
        }
        directionalAmbient = Self.keyframes(from: frames.compactMap(\.self))
        sky = WeatherSky(&fields)
        skipped = fields.finish()
    }

    /// Reads a field whose decoder returns nil for an unknown size, and tallies that size.
    private static func sized<Value>(
        _ fields: inout RecordFields,
        _ type: FourCC,
        _ decode: (inout BinaryReader) throws -> Value?
    ) -> Value? {
        guard let decoded = fields.read(type, decode) else { return nil }
        if decoded == nil {
            fields.note(.mismatch("WTHR \(type) has an unknown size"))
        }
        return decoded
    }

    // NAM0: array of 16-byte structs, each = sunrise/day/sunset/night RGBX.
    // Count varies (skyrim.esm drops trailing entries): 208/224/272 bytes seen.
    // Derive count from size; skip sizes not divisible by 16 rather than guess.
    private static func readColorLayers(_ reader: inout BinaryReader) throws -> [Colors]? {
        let count = reader.data.count
        guard count > 0, count % 16 == 0 else { return nil }
        let bytes = [UInt8](reader.data)
        var layers: [Colors] = []
        for _ in 0 ..< (count / 16) {
            try layers.append(Colors(
                sunrise: readColor(&reader),
                day: readColor(&reader),
                sunset: readColor(&reader),
                night: readColor(&reader)
            ))
        }
        return effectLightingFilled(layers, bytes: bytes)
    }

    /// An effect lighting entry whose four bytes are all zero takes the sunlight entry
    /// of the same time of day, as the game loads it.
    private static func effectLightingFilled(_ layers: [Colors], bytes: [UInt8]) -> [Colors] {
        let effect = Component.effectLighting.rawValue
        let sunlight = Component.sunlight.rawValue
        guard layers.count > effect else { return layers }
        func isZero(_ time: Int) -> Bool {
            let start = effect * 16 + time * 4
            return bytes[start ..< start + 4].allSatisfy { $0 == 0 }
        }
        let source = layers[effect]
        let light = layers[sunlight]
        var result = layers
        result[effect] = Colors(
            sunrise: isZero(0) ? light.sunrise : source.sunrise,
            day: isZero(1) ? light.day : source.day,
            sunset: isZero(2) ? light.sunset : source.sunset,
            night: isZero(3) ? light.night : source.night
        )
        return result
    }

    // FNAM: 32-byte (8-float) SSE structure; legacy 16-byte (4-float) variant
    // carries only the near/far pairs. Other sizes skipped.
    private static func readFog(_ reader: inout BinaryReader) throws -> FogDistances? {
        let count = reader.data.count
        guard count == 32 || count == 16 else { return nil }
        let dayNear = try reader.readFloat32()
        let dayFar = try reader.readFloat32()
        let nightNear = try reader.readFloat32()
        let nightFar = try reader.readFloat32()
        guard count == 32 else {
            return FogDistances(
                dayNear: dayNear, dayFar: dayFar, nightNear: nightNear, nightFar: nightFar,
                dayPow: nil, nightPow: nil, dayMax: nil, nightMax: nil
            )
        }
        return try FogDistances(
            dayNear: dayNear, dayFar: dayFar, nightNear: nightNear, nightFar: nightFar,
            dayPow: reader.readFloat32(), nightPow: reader.readFloat32(),
            dayMax: reader.readFloat32(), nightMax: reader.readFloat32()
        )
    }

    /// A 17-byte `DATA` has no wind direction bytes and loads with no wind direction.
    private static func readData(_ reader: inout BinaryReader) throws -> WeatherData? {
        let hasWindDirection = reader.data.count == 19
        guard hasWindDirection || reader.data.count == 17 else { return nil }
        let windSpeed = try Float(reader.readUInt8()) / 255
        _ = try reader.read(count: 2) // unknown, always 0
        let transDelta = try Float(reader.readUInt8()) / 255
        let sunGlare = try Float(reader.readUInt8()) / 255
        let sunDamage = try Float(reader.readUInt8()) / 255
        let precipBeginFadeIn = try Float(reader.readUInt8()) / 255
        let precipEndFadeOut = try Float(reader.readUInt8()) / 255
        let thunderBeginFadeIn = try Float(reader.readUInt8()) / 255
        let thunderEndFadeOut = try Float(reader.readUInt8()) / 255
        let thunderFrequency = try reader.readUInt8()
        let flags = try reader.readUInt8()
        let lightningColor = try readRGB(&reader)
        let visualEffectBegin = try Float(reader.readUInt8()) / 255
        let visualEffectEnd = try Float(reader.readUInt8()) / 255
        // uint8 -> degrees: full byte range maps to the CK's 0-360 / 0-180.
        let windDirection = try hasWindDirection ? Float(reader.readUInt8()) / 255 * 360 : 0
        let windDirectionRange = try hasWindDirection ? Float(reader.readUInt8()) / 255 * 180 : 0
        return WeatherData(
            windSpeed: windSpeed,
            transDelta: transDelta,
            sunGlare: sunGlare,
            sunDamage: sunDamage,
            precipitationBeginFadeIn: precipBeginFadeIn,
            precipitationEndFadeOut: precipEndFadeOut,
            thunderBeginFadeIn: thunderBeginFadeIn,
            thunderEndFadeOut: thunderEndFadeOut,
            thunderFrequency: thunderFrequency,
            flags: flags,
            lightningColor: lightningColor,
            windDirection: windDirection,
            windDirectionRange: windDirectionRange,
            visualEffectBegin: visualEffectBegin,
            visualEffectEnd: visualEffectEnd
        )
    }

    // DALC: wbAmbientColors, six RGBX colors (X+/X-/Y+/Y-/Z+/Z-), then a specular
    // RGBX and a float Scale in the 32-byte layout. Below 24 bytes -> nil.
    private static func readDirectionalAmbient(
        _ reader: inout BinaryReader
    ) throws -> DirectionalAmbient? {
        guard reader.data.count >= 24 else { return nil }
        let colors = try DirectionalAmbientColors(
            positiveX: readColor(&reader),
            negativeX: readColor(&reader),
            positiveY: readColor(&reader),
            negativeY: readColor(&reader),
            positiveZ: readColor(&reader),
            negativeZ: readColor(&reader)
        )
        guard reader.data.count >= 32 else {
            return DirectionalAmbient(colors: colors, specular: nil, scale: nil)
        }
        let specular = try readColor(&reader)
        let scale = try reader.readFloat32()
        return DirectionalAmbient(colors: colors, specular: specular, scale: scale)
    }

    /// Maps the first four DALC keyframes to Sunrise/Day/Sunset/Night. Fewer
    /// than four -> nil: a partial set has no defined time-of-day mapping.
    private static func keyframes(
        from frames: [DirectionalAmbient]
    ) -> DirectionalAmbientKeyframes? {
        guard frames.count >= 4 else { return nil }
        return DirectionalAmbientKeyframes(
            sunrise: frames[0], day: frames[1], sunset: frames[2], night: frames[3]
        )
    }

    /// RGBX color: three channels 0-255 then one pad byte (dropped).
    private static func readColor(_ reader: inout BinaryReader) throws -> SIMD3<Float> {
        let color = try readRGB(&reader)
        _ = try reader.readUInt8() // RGBX padding
        return color
    }

    /// Bare RGB triple, no pad (DATA lightning color).
    private static func readRGB(_ reader: inout BinaryReader) throws -> SIMD3<Float> {
        let red = try Float(reader.readUInt8()) / 255
        let green = try Float(reader.readUInt8()) / 255
        let blue = try Float(reader.readUInt8()) / 255
        return SIMD3(red, green, blue)
    }
}

/// Named NAM0 component accessors, in an extension so they stay off the struct's
/// body-length budget.
nonisolated extension Weather {
    /// Layer for a named component, nil if the record omitted that index.
    /// The glare fields fill their components, and a `NAM0` too short to hold fog far
    /// gives it the fog near colour, as the game loads them.
    public func colors(for component: Component) -> Colors? {
        switch component {
        case .sunGlare:
            if let glare = sky.sunGlare {
                return Colors(bytes: glare)
            }
        case .moonGlare:
            if let glare = sky.moonGlare {
                return Colors(bytes: glare)
            }
        case .fogFar:
            if (colors?.count ?? 0) <= component.rawValue {
                return colors(for: .fogNear)
            }
        default:
            break
        }
        guard let colors, component.rawValue < colors.count else { return nil }
        return colors[component.rawValue]
    }

    var skyUpper: Colors? {
        colors(for: .skyUpper)
    }

    var horizon: Colors? {
        colors(for: .horizon)
    }

    var sunGlare: Colors? {
        colors(for: .sunGlare)
    }
}

nonisolated extension Weather.Colors {
    /// RGBA bytes per time of day, such as the glare fields; the alpha is dropped.
    init(bytes: TimeOfDayValues<SIMD4<UInt8>>) {
        func rgb(_ value: SIMD4<UInt8>) -> SIMD3<Float> {
            SIMD3(Float(value.x), Float(value.y), Float(value.z)) / 255
        }
        self.init(
            sunrise: rgb(bytes.sunrise), day: rgb(bytes.day),
            sunset: rgb(bytes.sunset), night: rgb(bytes.night)
        )
    }
}
