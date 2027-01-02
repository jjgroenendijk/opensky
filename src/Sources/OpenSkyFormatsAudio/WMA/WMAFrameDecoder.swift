// Decodes one WMA frame: a run of blocks whose lengths add up to the frame length.
// Field order and sources: docs/skyrim/formats/wma.md.

nonisolated struct WMAFrameDecoder {
    let layout: WMAStreamLayout
    private var channels: [WMAChannel]
    /// Nil when the stream does not use noise coding.
    private var noise: WMANoise?
    private var buffers: WMATransformBuffers
    /// Size indices of the blocks around the current position.
    private var previousSize = 0
    private var currentSize = 0
    private var nextSize = 0
    /// True when the next block carries all three sizes.
    private var readsAllSizes = true

    init(layout: WMAStreamLayout) {
        self.layout = layout
        channels = Array(
            repeating: WMAChannel(frameLength: layout.frameLength), count: layout.channelCount
        )
        noise = layout.usesNoise ? WMANoise() : nil
        buffers = WMATransformBuffers(frameLength: layout.frameLength)
    }

    /// The first frame that starts inside a packet carries all three block sizes again.
    mutating func restartSizes() {
        readsAllSizes = true
    }

    /// Appends one frame of interleaved samples to `output`.
    mutating func decodeFrame(_ reader: inout WMABitReader, into output: inout [Float]) throws {
        var position = 0
        while position < layout.frameLength {
            try readSizes(&reader)
            let neighbours = WMABlockNeighbours(
                previous: layout.blocks[previousSize],
                current: layout.blocks[currentSize],
                next: layout.blocks[nextSize]
            )
            guard position + neighbours.current.length <= layout.frameLength else {
                throw WMAError.malformedPacket("blocks are longer than the frame")
            }
            try readBlock(&reader, block: neighbours.current)
            for index in channels.indices {
                channels[index].addBlock(at: position, neighbours: neighbours, buffers: &buffers)
            }
            position += neighbours.current.length
        }
        appendFrame(to: &output)
        for index in channels.indices {
            channels[index].endFrame()
        }
    }

    /// Appends the samples that wait for a next frame.
    func appendFrame(to output: inout [Float]) {
        let start = output.count
        output.append(
            contentsOf: repeatElement(0, count: layout.frameLength * layout.channelCount)
        )
        for index in channels.indices {
            channels[index].writeFrame(
                into: &output, from: start + index, stride: layout.channelCount
            )
        }
    }

    private mutating func readSizes(_ reader: inout WMABitReader) throws {
        guard layout.usesVariableBlocks else { return }
        if readsAllSizes {
            readsAllSizes = false
            previousSize = try readSize(&reader)
            currentSize = try readSize(&reader)
        } else {
            previousSize = currentSize
            currentSize = nextSize
        }
        nextSize = try readSize(&reader)
    }

    private func readSize(_ reader: inout WMABitReader) throws -> Int {
        let size = reader.read(WMAStreamLayout.floorLog2(layout.blocks.count - 1) + 1)
        guard size < layout.blocks.count else {
            throw WMAError.malformedPacket("block size index \(size)")
        }
        return size
    }

    private mutating func readBlock(_ reader: inout WMABitReader, block: WMABlockLayout) throws {
        let isMidSide = channels.count == 2 && reader.readFlag()
        for index in channels.indices {
            channels[index].isCoded = reader.readFlag()
        }
        if channels.contains(where: \.isCoded) {
            let totalGain = try readTotalGain(&reader)
            try readNoiseGains(&reader, block: block)
            try readCurves(&reader, block: block)
            let escape = WMAEscapeWidths(totalGain: totalGain, frameBits: layout.frameBits)
            for index in channels.indices where channels[index].isCoded {
                let code = layout.coefficientCodes[isMidSide ? index : 0]
                try channels[index].readCoefficients(
                    &reader, block: block, code: code, escape: escape
                )
            }
            for index in channels.indices where channels[index].isCoded {
                channels[index].dequantize(block: block, totalGain: totalGain, noise: &noise)
            }
        }
        for index in channels.indices where !channels[index].isCoded {
            for entry in 0 ..< block.length {
                channels[index].spectrum[entry] = 0
            }
        }
        if isMidSide { splitMidSide(length: block.length) }
    }

    private func readTotalGain(_ reader: inout WMABitReader) throws -> Int {
        var gain = 1
        while true {
            guard reader.bitsLeft >= 7 else {
                throw WMAError.malformedPacket("packet ends in the total gain")
            }
            let part = reader.read(7)
            gain += part
            if part != 127 { return gain }
        }
    }

    private mutating func readNoiseGains(
        _ reader: inout WMABitReader, block: WMABlockLayout
    ) throws {
        guard noise != nil else { return }
        for index in channels.indices where channels[index].isCoded {
            channels[index].noiseGains = block.highBands.map { _ in reader.readFlag() ? 0 : nil }
        }
        for index in channels.indices where channels[index].isCoded {
            var last: Int?
            for band in block.highBands.indices where channels[index].noiseGains[band] != nil {
                let gain: Int
                if let last {
                    guard let symbol = WMACodeTables.highBandGainSteps.decode(&reader) else {
                        throw WMAError.malformedPacket("unknown noise gain code")
                    }
                    gain = last + symbol - 18
                } else {
                    gain = reader.read(7) - 19
                }
                channels[index].noiseGains[band] = gain
                last = gain
            }
        }
    }

    private mutating func readCurves(_ reader: inout WMABitReader, block: WMABlockLayout) throws {
        let hasNewCurves = block.shift == 0 || reader.readFlag()
        for index in channels.indices where channels[index].isCoded {
            if hasNewCurves {
                try channels[index].readCurve(&reader, block: block)
            } else if channels[index].curveShift == nil {
                throw WMAError.malformedPacket("block reuses exponents that were never sent")
            }
        }
    }

    /// Channel 0 holds the sum and channel 1 the difference. Without a coded channel 1,
    /// its zeros make both sides equal.
    private mutating func splitMidSide(length: Int) {
        for index in 0 ..< length {
            let middle = channels[0].spectrum[index]
            let side = channels[1].spectrum[index]
            channels[0].spectrum[index] = middle + side
            channels[1].spectrum[index] = middle - side
        }
    }
}
