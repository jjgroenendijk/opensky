// WMA version 2 decoder: packets in, interleaved Float PCM out. A frame can start in one
// packet and end in the next, so the decoder keeps the unread tail of each packet.
// Packet layout and sources: docs/skyrim/formats/wma.md.

public import Foundation

nonisolated public final class WMAStreamDecoder {
    private static let maximumTailBytes = 32768

    public let format: WMAStreamFormat
    private var frames: WMAFrameDecoder
    /// The bytes that hold the start of an unfinished frame.
    private var tail: [UInt8] = []
    /// Bits at the start of `tail` that belong to the frame before it.
    private var tailSkip = 0
    /// Samples still to drop: the first two frames hold only the fade-in of the codec.
    private var samplesToDrop: Int
    private var hasEnded = false

    public init(format: WMAStreamFormat) throws {
        self.format = format
        frames = try WMAFrameDecoder(layout: WMAStreamLayout(format: format))
        samplesToDrop = 2 * frames.layout.frameLength * format.channelCount
    }

    /// Decodes one packet of `blockAlign` bytes. An empty packet gives no samples. After an
    /// error the decoder goes on with the next packet.
    public func decode(packet: Data) throws -> [Float] {
        guard !packet.isEmpty else { return [] }
        guard packet.count >= format.blockAlign else {
            throw WMAError.malformedPacket("\(packet.count) of \(format.blockAlign) bytes")
        }
        let bytes = [UInt8](packet.prefix(format.blockAlign))
        var output: [Float] = []
        if frames.layout.usesReservoir {
            try decodeReservoirPacket(bytes, into: &output)
        } else {
            var reader = WMABitReader(bytes: bytes)
            try frames.decodeFrame(&reader, into: &output)
        }
        return dropStart(of: output)
    }

    /// Gives the last frame, which still waited for an overlap. A second call gives nothing.
    public func flush() -> [Float] {
        guard !hasEnded else { return [] }
        hasEnded = true
        var output: [Float] = []
        frames.appendFrame(to: &output)
        return dropStart(of: output)
    }

    /// Forgets the unfinished frame, so that decoding can go on at another packet.
    public func reset() {
        clearTail()
        hasEnded = false
        samplesToDrop = 2 * frames.layout.frameLength * format.channelCount
    }

    private func dropStart(of output: [Float]) -> [Float] {
        guard samplesToDrop > 0 else { return output }
        let dropped = min(samplesToDrop, output.count)
        samplesToDrop -= dropped
        return Array(output.dropFirst(dropped))
    }

    private func clearTail() {
        tail = []
        tailSkip = 0
    }

    private func decodeReservoirPacket(_ bytes: [UInt8], into output: inout [Float]) throws {
        var reader = WMABitReader(bytes: bytes)
        reader.skip(4)
        // The count includes the frame that ends here. Without its start it is lost.
        let frameCount = reader.read(4) - (tail.isEmpty ? 1 : 0)
        guard frameCount >= 0 else {
            throw WMAError.malformedPacket("packet without a frame")
        }
        guard frameCount > 0 else {
            try extendTail(with: bytes.dropFirst())
            return
        }
        do {
            try decodeFrames(frameCount, reader: &reader, bytes: bytes, into: &output)
        } catch {
            clearTail()
            throw error
        }
    }

    private func decodeFrames(
        _ frameCount: Int, reader: inout WMABitReader, bytes: [UInt8], into output: inout [Float]
    ) throws {
        let carriedBits = reader.read(frames.layout.reservoirFieldWidth)
        guard carriedBits <= reader.bitsLeft else {
            throw WMAError.malformedPacket("\(carriedBits) bits carried over")
        }
        var remaining = frameCount
        if tail.isEmpty {
            reader.skip(carriedBits)
        } else {
            try decodeJoinedFrame(&reader, carriedBits: carriedBits, into: &output)
            remaining -= 1
        }
        frames.restartSizes()
        for _ in 0 ..< remaining {
            try frames.decodeFrame(&reader, into: &output)
        }
        guard !reader.isOverrun else {
            throw WMAError.malformedPacket("frames are longer than the packet")
        }
        clearTail()
        tailSkip = reader.position & 7
        try extendTail(with: bytes.dropFirst(reader.position >> 3))
    }

    /// The frame whose start is in `tail` and whose last `carriedBits` bits are in `reader`.
    private func decodeJoinedFrame(
        _ reader: inout WMABitReader, carriedBits: Int, into output: inout [Float]
    ) throws {
        var joined = tail
        let bitCount = joined.count * 8 + carriedBits
        var bitsToCopy = carriedBits
        while bitsToCopy > 0 {
            let width = min(8, bitsToCopy)
            joined.append(UInt8(reader.read(width) << (8 - width)))
            bitsToCopy -= width
        }
        var joinedReader = WMABitReader(bytes: joined, bitCount: bitCount, position: tailSkip)
        try frames.decodeFrame(&joinedReader, into: &output)
    }

    private func extendTail(with bytes: ArraySlice<UInt8>) throws {
        guard tail.count + bytes.count <= Self.maximumTailBytes else {
            clearTail()
            throw WMAError.malformedPacket("unfinished frame is too long")
        }
        tail.append(contentsOf: bytes)
    }
}
