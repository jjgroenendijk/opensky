// LIGH base-light decoder. DATA is the exact 48-byte Skyrim layout.
//
// References:
// - UESP LIGH: https://en.uesp.net/wiki/Skyrim_Mod:Mod_File_Format/LIGH
// - xEdit dev-4.1.6 wbDefinitionsTES5.pas, LIGH DATA flag list

import Foundation
public import OpenSkyFormatsCore
import simd

nonisolated public struct LightRecord: Sendable {
    private struct DecodedData {
        let time: Int32
        let radius: UInt32
        let color: SIMD3<Float>
        let flags: Flags
        let falloff: Float
        let fieldOfView: Float
        let nearClip: Float
        let flicker: FlickerEffect
        let itemValue: ItemValue
    }

    /// DATA offsets 28 to 39. Read raw; docs/skyrim/formats/lighting.md has the units.
    public struct FlickerEffect: Equatable, Sendable {
        public let period: Float
        public let intensityAmplitude: Float
        public let movementAmplitude: Float
    }

    public struct Flags: OptionSet, Equatable, Sendable {
        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        public static let canBeCarried = Flags(rawValue: 0x0002)
        static let negative = Flags(rawValue: 0x0004)
        public static let flicker = Flags(rawValue: 0x0008)
        static let offByDefault = Flags(rawValue: 0x0020)
        public static let flickerSlow = Flags(rawValue: 0x0040)
        public static let pulse = Flags(rawValue: 0x0080)
        public static let pulseSlow = Flags(rawValue: 0x0100)
        static let spotLight = Flags(rawValue: 0x0200)
        public static let shadowSpotlight = Flags(rawValue: 0x0400)
        public static let shadowHemisphere = Flags(rawValue: 0x0800)
        public static let shadowOmnidirectional = Flags(rawValue: 0x1000)
        /// Lights only objects in the rooms its portals reach.
        public static let portalStrict = Flags(rawValue: 0x2000)
        static let inverseSquare = Flags(rawValue: 0x4000)
    }

    public let formID: FormID
    public let editorID: String?
    public let time: Int32
    public let radius: UInt32
    public let color: SIMD3<Float>
    public let flags: Flags
    public let falloffExponent: Float
    /// DATA, degrees: a shadow spotlight's full cone, read as 90 when 0.
    public let fieldOfView: Float
    /// DATA: a shadow spotlight's near plane, used as stored.
    public let nearClip: Float
    public let flicker: FlickerEffect
    public let fade: Float
    /// DATA value and weight, which only a light that can be carried uses.
    public let itemValue: ItemValue
    /// See `ModelBase.neverFadesFlag`.
    public let neverFades: Bool
    /// See `ModelBase.onlyFadesInFlag`.
    public let onlyFadesIn: Bool

    /// One of the three shadow types; without one the light is a plain omnidirectional light.
    public var castsShadows: Bool {
        !flags.isDisjoint(with: [.shadowSpotlight, .shadowHemisphere, .shadowOmnidirectional])
    }

    /// Whether a placed reference of it makes a light. One that is off by default shines only
    /// while an actor holds it. The game reads the spot light flag nowhere.
    public var shinesWhenPlaced: Bool {
        !flags.contains(.offByDefault)
    }

    /// The colour a light adds: a negative light takes its colour away.
    public var addedColor: SIMD3<Float> {
        flags.contains(.negative) ? -color : color
    }

    /// The fields lighting does not read: model, name, sound, scripts.
    public let details: LightDetails
    public let skipped: FieldTally

    /// Decodes with FULL read as inline text.
    public init(record: ESMRecord) throws {
        try self.init(record: record, localized: false)
    }

    public init(record: ESMRecord, localized: Bool) throws {
        guard record.type == "LIGH" else {
            throw ESMError.malformed("expected LIGH record, got \(record.type)")
        }
        var rest = try RecordFields(record: record, type: "LIGH", localized: localized)
        let recordID = rest.formID
        formID = recordID
        neverFades = record.flags.rawValue & ModelBase.neverFadesFlag != 0
        onlyFadesIn = record.flags.rawValue & ModelBase.onlyFadesInFlag != 0
        var editorID: String?
        var decoded: DecodedData?
        var fade: Float = 1
        try rest.readEach { field in
            var reader = BinaryReader(field.data)
            switch field.type {
            case "EDID":
                editorID = try reader.readZString()
            case "DATA":
                guard field.data.count == 48 else {
                    throw ESMError.malformed(
                        "LIGH \(recordID) DATA has \(field.data.count) bytes, expected 48"
                    )
                }
                decoded = try Self.decodeData(&reader)
            case "FNAM":
                if field.data.count >= 4 {
                    fade = try reader.readFloat32()
                }
            default:
                return false
            }
            return true
        }
        details = LightDetails(&rest)
        skipped = rest.finish()
        guard let decoded else {
            throw ESMError.malformed("LIGH \(formID) has no DATA field")
        }
        self.editorID = editorID
        time = decoded.time
        radius = decoded.radius
        color = decoded.color
        flags = decoded.flags
        falloffExponent = decoded.falloff
        fieldOfView = decoded.fieldOfView
        nearClip = decoded.nearClip
        flicker = decoded.flicker
        self.fade = fade
        itemValue = decoded.itemValue
    }

    private static func decodeData(_ reader: inout BinaryReader) throws -> DecodedData {
        let time = try Int32(bitPattern: reader.readUInt32())
        let radius = try reader.readUInt32()
        let color = try readColor(&reader)
        let flags = try Flags(rawValue: reader.readUInt32())
        let falloff = try reader.readFloat32()
        let fieldOfView = try reader.readFloat32()
        let nearClip = try reader.readFloat32()
        let flicker = try FlickerEffect(
            period: reader.readFloat32(),
            intensityAmplitude: reader.readFloat32(),
            movementAmplitude: reader.readFloat32()
        )
        let itemValue = try ItemValue(
            value: Int32(bitPattern: reader.readUInt32()), weight: reader.readFloat32()
        )
        return DecodedData(
            time: time, radius: radius, color: color, flags: flags, falloff: falloff,
            fieldOfView: fieldOfView, nearClip: nearClip, flicker: flicker, itemValue: itemValue
        )
    }

    private static func readColor(_ reader: inout BinaryReader) throws -> SIMD3<Float> {
        let red = try Float(reader.readUInt8()) / 255
        let green = try Float(reader.readUInt8()) / 255
        let blue = try Float(reader.readUInt8()) / 255
        _ = try reader.readUInt8()
        return SIMD3(red, green, blue)
    }
}

/// LIGH fields beyond the light itself; a carriable torch uses most of them.
/// xEdit dev-4.1.6 `LIGH`.
nonisolated public struct LightDetails: Equatable, Sendable {
    public let bounds: ObjectBounds?
    public let model: ModelData?
    /// FULL — the name of a carriable light.
    public let name: LString?
    let iconPath: String?
    let messageIconPath: String?
    /// SNAM — the SNDR the light loops.
    public let sound: FormID?
    /// LNAM — lens flare.
    let lensFlare: FormID?
    let destructible: Destructible?
    public let scriptData: ScriptData

    init(_ fields: inout RecordFields) {
        bounds = fields.bounds()
        model = fields.model()
        name = fields.lstring("FULL")
        iconPath = fields.zstring("ICON")
        messageIconPath = fields.zstring("MICO")
        sound = fields.formID("SNAM")
        lensFlare = fields.formID("LNAM")
        destructible = fields.destructible()
        scriptData = fields.scriptData()
    }
}
