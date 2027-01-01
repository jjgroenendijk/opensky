// The header fields of a WMA version 2 stream, and the values the decoder derives
// from them. Rules and sources: docs/skyrim/formats/wma.md.

public import Foundation

nonisolated public enum WMAError: Error, Equatable, Sendable {
    /// A header field is outside the range WMA version 2 defines.
    case invalidFormat(String)
    /// A valid stream that uses a mode no Skyrim file has.
    case unsupported(String)
    /// The bits of a packet break the format.
    case malformedPacket(String)
}

nonisolated public struct WMAStreamFormat: Equatable, Sendable {
    public let channelCount: Int
    public let sampleRate: Int
    /// The size of one packet in bytes.
    public let blockAlign: Int
    /// Bits per second.
    public let bitRate: Int
    /// The codec bytes after the WAVEFORMATEX header. xWMA has none.
    public let extraData: Data

    public init(
        channelCount: Int, sampleRate: Int, blockAlign: Int, bitRate: Int, extraData: Data = Data()
    ) {
        self.channelCount = channelCount
        self.sampleRate = sampleRate
        self.blockAlign = blockAlign
        self.bitRate = bitRate
        self.extraData = extraData
    }
}

/// Stream-wide values, derived once from the header.
nonisolated struct WMAStreamLayout: Sendable {
    /// The feature bits an xWMA stream means when it has no extra data.
    private static let xwmaFlags = 0x1F

    let channelCount: Int
    let frameLength: Int
    let usesReservoir: Bool
    let usesVariableBlocks: Bool
    /// Width of the packet field that gives the bits left from the previous packet.
    let reservoirFieldWidth: Int
    let usesNoise: Bool
    /// One layout per block size, the full frame first.
    let blocks: [WMABlockLayout]
    let coefficientCodes: [WMACoefficientCode]

    var frameBits: Int {
        frameLength.trailingZeroBitCount
    }

    init(format: WMAStreamFormat) throws {
        try Self.validate(format)
        let flags = try Self.flags(of: format.extraData)
        let rate = format.sampleRate
        let frameLength = rate <= 16000 ? 512 : rate <= 22050 ? 1024 : 2048
        let bitsPerSample = Float(format.bitRate) / Float(format.channelCount * rate)
        let scaledBits = format.channelCount == 2 ? bitsPerSample * 1.6 : bitsPerSample
        let bytesPerFrame = Int(bitsPerSample * Float(frameLength) / 8 + 0.5)
        let offsetBits = Self.floorLog2(bytesPerFrame) + 2
        guard offsetBits <= 22 else {
            throw WMAError.invalidFormat("bit rate \(format.bitRate)")
        }
        let noiseShare = Self.noiseShare(
            sampleRate: rate, bitsPerSample: bitsPerSample, scaledBits: scaledBits
        )
        channelCount = format.channelCount
        self.frameLength = frameLength
        usesReservoir = flags & 2 != 0
        usesVariableBlocks = flags & 4 != 0
        reservoirFieldWidth = offsetBits + 3
        usesNoise = noiseShare != nil
        coefficientCodes = WMACodeTables.coefficientCodes(
            sampleRate: rate, scaledBitsPerSample: scaledBits
        )
        var halvings = 0
        if flags & 4 != 0 {
            let extra = format.bitRate / format.channelCount >= 32000 ? 2 : 0
            halvings = min((flags >> 3 & 3) + 1 + extra, frameLength.trailingZeroBitCount - 7)
        }
        let noiseStart = Float(rate) / 2 * (noiseShare ?? 1)
        blocks = (0 ... halvings).map {
            WMABlockLayout(
                frameLength: frameLength, shift: $0, sampleRate: rate, noiseStart: noiseStart
            )
        }
    }

    private static func validate(_ format: WMAStreamFormat) throws {
        guard (1 ... 2).contains(format.channelCount) else {
            throw WMAError.invalidFormat("channel count \(format.channelCount)")
        }
        guard (1 ... 50000).contains(format.sampleRate) else {
            throw WMAError.invalidFormat("sample rate \(format.sampleRate)")
        }
        guard format.blockAlign > 0 else {
            throw WMAError.invalidFormat("block align \(format.blockAlign)")
        }
        guard format.bitRate > 0 else {
            throw WMAError.invalidFormat("bit rate \(format.bitRate)")
        }
    }

    private static func flags(of extraData: Data) throws -> Int {
        guard !extraData.isEmpty else { return xwmaFlags }
        let bytes = [UInt8](extraData)
        var flags = bytes.count >= 6 ? Int(bytes[4]) | Int(bytes[5]) << 8 : 0
        // A word of exactly 0x000D in eight bytes or more comes from an encoder that sets
        // the variable block bit but writes blocks of one size.
        if bytes.count >= 8, flags == 0x000D { flags &= ~4 }
        guard flags & 1 != 0 else {
            throw WMAError.unsupported("line spectral exponents")
        }
        return flags
    }

    static func floorLog2(_ value: Int) -> Int {
        value > 0 ? Int.bitWidth - 1 - value.leadingZeroBitCount : 0
    }

    /// The share of the spectrum below the noise bands, or nil when noise coding is off.
    private static func noiseShare(
        sampleRate: Int, bitsPerSample: Float, scaledBits: Float
    ) -> Float? {
        switch sampleRate {
        case 44100...:
            scaledBits >= 0.61 ? nil : 0.4
        case 22050...:
            scaledBits >= 1.16 ? nil : scaledBits >= 0.72 ? 0.7 : 0.6
        case 16000...:
            bitsPerSample > 0.5 ? 0.5 : 0.3
        case 11025...:
            0.7
        case 8000...:
            bitsPerSample <= 0.625 ? 0.5 : bitsPerSample > 0.75 ? nil : 0.65
        default:
            bitsPerSample >= 0.8 ? 0.75 : bitsPerSample >= 0.6 ? 0.6 : 0.5
        }
    }
}
