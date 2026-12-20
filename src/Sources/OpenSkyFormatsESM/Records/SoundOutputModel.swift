// SOPM sound output model and REVB reverb parameters: how a sound reaches the
// speakers and how a room colors it. Layout and sources:
// docs/skyrim/formats/sound-output-reverb.md.

public import Foundation
public import OpenSkyFormatsCore

nonisolated public struct SoundOutputModel: Equatable, Sendable {
    /// ANAM, 20 bytes.
    public struct Attenuation: Equatable, Sendable {
        public let minimumDistance: Float
        public let maximumDistance: Float
        /// Five curve points, each 0 to 100.
        public let curve: [UInt8]
    }

    public let formID: FormID
    public let editorID: String?
    /// NAM1 byte 0, or the old FNAM: 0x01 attenuates with distance, 0x02 allows rumble.
    public let flags: UInt8?
    /// NAM1 byte 3; the old FNAM sets it to 50.
    public let reverbSendPercent: UInt8?
    /// MNAM: 0 uses HRTF, 1 defined speaker output. A model without it is type 0.
    public let type: UInt32
    /// ONAM or the old SNAM over the default matrix: per input channel (mono, stereo
    /// left, stereo right) the level for each of 8 speakers (L, R, C, LFE, RL, RR, BL,
    /// BR). Empty when neither field builds one.
    public let channelMatrix: [[UInt8]]
    public let attenuation: Attenuation?
    /// CNAM: the game skips it, so it is kept raw.
    public let leftovers: [FourCC: Data]
    public let skipped: FieldTally

    /// The matrix ONAM and SNAM start from
    /// (docs/skyrim/formats/sound-output-reverb.md#speaker-levels).
    public static let defaultMatrix: [[UInt8]] = [
        [100, 100, 0, 0, 50, 50, 50, 50],
        [100, 0, 0, 0, 50, 0, 50, 0],
        [0, 100, 0, 0, 0, 50, 0, 50]
    ]

    public init(record: ESMRecord) throws {
        var fields = try RecordFields(record: record, type: "SOPM")
        formID = fields.formID
        editorID = fields.editorID()
        var flagsWord: [UInt8]?
        var type: UInt32 = 0
        var matrix: [[UInt8]] = []
        var attenuation: Attenuation?
        var leftovers: [FourCC: Data] = [:]
        // Old and new fields write the same values, so the later one in the record wins.
        fields.readEach { field in
            let bytes = [UInt8](field.data)
            switch field.type {
            case "NAM1":
                flagsWord = Self.word(bytes)
            case "FNAM":
                var word = Self.word(bytes)
                word[3] = 50
                flagsWord = word
            case "MNAM":
                guard bytes.count == 4 else { return true }
                type = UInt32(bytes[0]) | UInt32(bytes[1]) << 8 | UInt32(bytes[2]) << 16
                    | UInt32(bytes[3]) << 24
            case "ONAM":
                matrix = Self.overlay(bytes, rows: [0, 1, 2])
            case "SNAM":
                matrix = Self.oldMatrix(bytes)
            case "ANAM":
                attenuation = Self.attenuation(bytes)
            case "CNAM":
                leftovers[field.type] = field.data
            default:
                return false
            }
            return true
        }
        flags = flagsWord?[0]
        reverbSendPercent = flagsWord?[3]
        self.type = type
        channelMatrix = matrix
        self.attenuation = attenuation
        self.leftovers = leftovers
        skipped = fields.finish()
    }

    /// Up to 4 bytes over a zero word.
    private static func word(_ bytes: [UInt8]) -> [UInt8] {
        (0 ..< 4).map { $0 < bytes.count ? bytes[$0] : 0 }
    }

    /// `bytes` copied row by row over the default matrix, into `rows` in order.
    private static func overlay(_ bytes: [UInt8], rows: [Int]) -> [[UInt8]] {
        var matrix = defaultMatrix
        for (index, row) in rows.enumerated() {
            for speaker in 0 ..< 8 where index * 8 + speaker < bytes.count {
                matrix[row][speaker] = bytes[index * 8 + speaker]
            }
        }
        return matrix
    }

    /// One row fills mono, two fill stereo left and right, any other count keeps the
    /// defaults, and under 8 bytes builds no matrix.
    private static func oldMatrix(_ bytes: [UInt8]) -> [[UInt8]] {
        switch bytes.count / 8 {
        case 0: []
        case 1: overlay(bytes, rows: [0])
        case 2: overlay(bytes, rows: [1, 2])
        default: defaultMatrix
        }
    }

    /// A short ANAM keeps the defaults for the parts it does not hold.
    private static func attenuation(_ bytes: [UInt8]) -> Attenuation {
        func float(at offset: Int, default value: Float) -> Float {
            guard bytes.count >= offset + 4 else { return value }
            let bits = UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8
                | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24
            return Float(bitPattern: bits)
        }
        let defaults: [UInt8] = [100, 50, 20, 5, 0]
        return Attenuation(
            minimumDistance: float(at: 4, default: 70),
            maximumDistance: float(at: 8, default: 4000),
            curve: (0 ..< 5).map { 12 + $0 < bytes.count ? bytes[12 + $0] : defaults[$0] }
        )
    }
}

nonisolated public struct ReverbParameters: Equatable, Sendable {
    /// DATA, 14 bytes.
    public struct Properties: Equatable, Sendable {
        public let decayTimeMilliseconds: UInt16
        public let hfReferenceHertz: UInt16
        public let roomFilter: Int8
        public let roomHFFilter: Int8
        public let reflections: Int8
        public let reverbAmplitude: Int8
        /// Stored as hundredths.
        public let decayHFRatio: Float
        /// Scaled; xEdit gives no unit conversion.
        public let reflectDelay: UInt8
        public let reverbDelayMilliseconds: UInt8
        public let diffusionPercent: UInt8
        public let densityPercent: UInt8
        public let unknown: UInt8
    }

    public let formID: FormID
    public let editorID: String?
    public let properties: Properties?
    public let skipped: FieldTally

    public init(record: ESMRecord) throws {
        var fields = try RecordFields(record: record, type: "REVB")
        formID = fields.formID
        editorID = fields.editorID()
        properties = fields.read("DATA") { reader in
            try Properties(
                decayTimeMilliseconds: reader.readUInt16(), hfReferenceHertz: reader.readUInt16(),
                roomFilter: reader.readInt8(), roomHFFilter: reader.readInt8(),
                reflections: reader.readInt8(), reverbAmplitude: reader.readInt8(),
                decayHFRatio: Float(reader.readUInt8()) / 100, reflectDelay: reader.readUInt8(),
                reverbDelayMilliseconds: reader.readUInt8(), diffusionPercent: reader.readUInt8(),
                densityPercent: reader.readUInt8(), unknown: reader.readUInt8()
            )
        }
        skipped = fields.finish()
    }
}
