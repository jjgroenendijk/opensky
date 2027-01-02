// Streaming decode for one playing source: keeps an `AVAudioPlayerNode` fed
// with short PCM buffers instead of decoding the whole file up front.
// Threading model: docs/opensky/audio/audio.md. No code in this file runs on the audio
// render thread, so the locks here never block it.

@preconcurrency @unsafe public import AVFAudio
import Foundation
public import OpenSkyFormatsAudio
import OpenSkyFormatsCore
import Synchronization

nonisolated public final class AudioSourceStreamer: Sendable {
    /// At vanilla music rates one packet decodes to about 46 ms of PCM, so a
    /// chunk is about 0.75 s.
    static let packetsPerChunk = 16
    /// Refill starts when one buffer finishes, so about 1.5 s of margin remains.
    static let maxChunksInFlight = 3

    /// Decode state. The decode queue locks it, and `hold()` once per output change.
    nonisolated private struct DecodeState {
        var decoder: WMADecoder?
        var nextPacketIndex = 0
        var chunksInFlight = 0
        /// The first packet of each chunk in flight, oldest first.
        var chunkStarts: [Int] = []
        /// The engine stopped, so the chunks the node drops are not played.
        var held = false
        /// Counts the holds, so a late report of a chunk dropped before a hold is ignored.
        var generation = 0
        var drained = false
        var stopped = false
        /// A released loop plays to the end of its pass, then ends.
        var released = false
        /// A looping pass that decoded nothing ends instead of rewinding, so an
        /// unusable file never spins the decode queue.
        var passProducedSamples = false
    }

    private let queue: DispatchQueue
    private let node: AVAudioPlayerNode
    private let format: AVAudioFormat
    private let file: XWMFile
    private let downmixToMono: Bool
    /// The per-cell ambient bed rewinds at end of file, so it never finishes.
    private let loops: Bool
    private let state: Mutex<DecodeState>
    /// Polled by the main actor each audio tick.
    private let finished = Mutex(false)

    public var isFinished: Bool {
        finished.withLock { $0 }
    }

    /// The first packet of each chunk the node holds now.
    var scheduledChunkStarts: [Int] {
        state.withLock { $0.chunkStarts }
    }

    /// - Parameters:
    ///   - node: the player this streamer feeds. The engine attaches it.
    ///   - format: the node's connection format, mono for positional sources.
    ///   - downmixToMono: the environment node plays stereo flat, unpositioned.
    ///   - startPacket: the first packet played; a looping stream still rewinds to 0.
    ///   - queue: the engine's shared serial decode queue.
    public init(
        file: XWMFile,
        node: AVAudioPlayerNode,
        format: AVAudioFormat,
        downmixToMono: Bool,
        loops: Bool = false,
        startPacket: Int = 0,
        queue: DispatchQueue
    ) {
        self.file = file
        self.node = node
        self.format = format
        self.downmixToMono = downmixToMono
        self.loops = loops
        self.queue = queue
        state = Mutex(DecodeState(nextPacketIndex: startPacket))
    }

    /// Starts decoding on the decode queue. The caller starts the player node.
    public func start() {
        queue.async { [self] in
            let parameters = AudioCodecParameters(xwm: file.codec)
            let started = state.withLock { decode in
                decode.decoder = attempt { try WMADecoder(parameters: parameters) }
                guard decode.decoder != nil else { return false }
                scheduleMore(&decode)
                return true
            }
            if !started {
                markFinished()
            }
        }
    }

    /// Lets a looping stream finish the pass it is in instead of rewinding.
    public func requestRelease() {
        queue.async { [self] in
            state.withLock { $0.released = true }
        }
    }

    /// The engine also stops the node, which drops scheduled buffers and fires
    /// their completions; this flag stops the queue from scheduling more.
    func requestStop() {
        queue.async { [self] in
            state.withLock { $0.stopped = true }
            markFinished()
        }
    }

    /// Call it before the node stops for an output change: the chunks it drops then play
    /// again after `resume()`.
    func hold() {
        state.withLock { decode in
            guard !decode.held else { return }
            decode.held = true
            decode.generation += 1
            decode.chunksInFlight = 0
            if let first = decode.chunkStarts.first {
                decode.nextPacketIndex = first
                decode.drained = false
            }
            decode.chunkStarts = []
        }
    }

    /// Decodes again from the chunk that was playing. The caller starts the node.
    func resume() {
        queue.async { [self] in
            state.withLock { decode in
                guard decode.held else { return }
                decode.held = false
                decode.decoder?.reset()
                scheduleMore(&decode)
            }
        }
    }

    // MARK: - Decode queue

    private func scheduleMore(_ decode: inout DecodeState) {
        while
            !decode.stopped, !decode.held, !decode.drained,
            decode.chunksInFlight < Self.maxChunksInFlight
        {
            let start = decode.nextPacketIndex
            guard let samples = decodeNextChunk(&decode), !samples.isEmpty else { continue }
            guard
                let buffer = Self.makeBuffer(
                    samples: samples,
                    sourceChannelCount: file.codec.channelCount,
                    downmixToMono: downmixToMono,
                    format: format
                )
            else {
                decode.drained = true
                break
            }
            decode.chunksInFlight += 1
            decode.chunkStarts.append(start)
            let generation = decode.generation
            // Completion fires on an AVFAudio queue; hop back to the decode queue.
            node.scheduleBuffer(buffer, completionCallbackType: .dataPlayedBack) { [weak self] _ in
                guard let self else { return }
                queue.async { self.chunkCompleted(generation: generation) }
            }
        }
        if decode.drained, !decode.held, decode.chunksInFlight == 0 {
            markFinished()
        }
    }

    /// Decodes up to `packetsPerChunk` packets. Returns nil after a decode
    /// error, so the source ends early but never traps.
    private func decodeNextChunk(_ decode: inout DecodeState) -> [Float]? {
        guard let decoder = decode.decoder else {
            decode.drained = true
            return nil
        }
        var samples: [Float] = []
        var packetsUsed = 0
        do {
            while packetsUsed < Self.packetsPerChunk {
                guard let packet = file.packet(at: decode.nextPacketIndex) else {
                    let tail = decoder.flush()
                    append(tail, to: &samples, state: &decode)
                    rewindOrDrain(&decode, decoder: decoder)
                    break
                }
                decode.nextPacketIndex += 1
                packetsUsed += 1
                try append(decoder.decode(packet: packet), to: &samples, state: &decode)
            }
        } catch {
            decode.drained = true
            return nil
        }
        return samples
    }

    private func append(_ decoded: [Float], to samples: inout [Float], state: inout DecodeState) {
        guard !decoded.isEmpty else { return }
        state.passProducedSamples = true
        samples.append(contentsOf: decoded)
    }

    private func rewindOrDrain(_ decode: inout DecodeState, decoder: WMADecoder) {
        guard
            Self.shouldRewind(
                loops: loops && !decode.released,
                passProducedSamples: decode.passProducedSamples,
                stopped: decode.stopped
            )
        else {
            decode.drained = true
            return
        }
        decoder.reset()
        decode.nextPacketIndex = 0
        decode.passProducedSamples = false
    }

    private func chunkCompleted(generation: Int) {
        // A stopped engine reports the chunks it dropped as played. `hold()` needs them, to
        // play on from the right one.
        guard node.engine?.isRunning == true else { return }
        state.withLock { decode in
            guard generation == decode.generation else { return }
            decode.chunksInFlight -= 1
            if decode.chunkStarts.count > decode.chunksInFlight {
                decode.chunkStarts.removeFirst()
            }
            if decode.drained || decode.stopped {
                if decode.chunksInFlight <= 0 {
                    markFinished()
                }
                return
            }
            scheduleMore(&decode)
        }
    }

    private func markFinished() {
        finished.withLock { $0 = true }
    }

    // MARK: - Policy + PCM packing (pure, unit-tested)

    /// Kept pure so a unit test can check it: no WMA fixture may enter the repo.
    static func shouldRewind(loops: Bool, passProducedSamples: Bool, stopped: Bool) -> Bool {
        loops && passProducedSamples && !stopped
    }

    /// Averages interleaved multi-channel PCM into one mono channel.
    static func monoDownmix(_ interleaved: [Float], channelCount: Int) -> [Float] {
        guard channelCount > 1 else { return interleaved }
        let frameCount = interleaved.count / channelCount
        var mono = [Float](repeating: 0, count: frameCount)
        let scale = 1 / Float(channelCount)
        for frame in 0 ..< frameCount {
            var sum: Float = 0
            for channel in 0 ..< channelCount {
                sum += interleaved[frame * channelCount + channel]
            }
            mono[frame] = sum * scale
        }
        return mono
    }

    /// Packs interleaved decoder output into a deinterleaved float PCM buffer
    /// matching `format`. Returns nil when the sample count does not fill whole
    /// frames or allocation fails.
    static func makeBuffer(
        samples: [Float],
        sourceChannelCount: Int,
        downmixToMono: Bool,
        format: AVAudioFormat
    ) -> AVAudioPCMBuffer? {
        guard sourceChannelCount > 0, samples.count % sourceChannelCount == 0 else {
            return nil
        }
        let payload = downmixToMono
            ? monoDownmix(samples, channelCount: sourceChannelCount)
            : samples
        let channelCount = downmixToMono ? 1 : sourceChannelCount
        guard Int(format.channelCount) == channelCount else { return nil }
        let frameCount = payload.count / channelCount
        guard
            frameCount > 0,
            let buffer = AVAudioPCMBuffer(
                pcmFormat: format,
                frameCapacity: AVAudioFrameCount(frameCount)
            ),
            let channels = unsafe buffer.floatChannelData
        else { return nil }
        for channel in 0 ..< channelCount {
            for frame in 0 ..< frameCount {
                unsafe channels[channel][frame] = payload[frame * channelCount + channel]
            }
        }
        buffer.frameLength = AVAudioFrameCount(frameCount)
        return buffer
    }
}
