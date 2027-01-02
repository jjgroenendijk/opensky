// Source lifecycle for WorldAudioEngine: start (positional and
// non-positional), finished-stream retirement, cell-unload
// purge. Split from WorldAudioEngine.swift (graph + volumes) to stay inside the
// file-size limits; gain ramps live in WorldAudioEngineFades.swift.

public import AVFAudio
import Foundation
public import OpenSkyFormatsAudio
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import simd

/// How a source reaches the main mixer. Explicit rather than inferred from the
/// category, so a caller can see which path it asked for.
nonisolated public enum AudioRouting: String, Sendable {
    /// Mono player node spatialized by the environment node.
    case positional
    /// Stereo player node wired straight into the category submix, with no
    /// distance attenuation, no panning and no world position.
    case nonPositional
}

/// One playing source. Reference type: identity is what the
/// retirement and readout rows track.
@MainActor
public final class ActiveAudioSource {
    public let id: Int
    /// Display name (the VFS path of the file being played).
    public let name: String
    public let category: AudioCategory
    public let routing: AudioRouting
    /// World position in native Skyrim units. Meaningless (and always zero)
    /// for a non-positional source.
    public internal(set) var worldPosition: SIMD3<Float>
    /// Exterior cell the position falls in — the purge key for cell unload.
    public internal(set) var cell: CellCoordinate
    /// Per-source gain, multiplied with the category, master and fade gains.
    public let gain: Float
    /// The plain ratio the file plays at, fixed at the start.
    public let rate: Float
    /// Continuous source: it restarts at the beginning instead of ending.
    public let loops: Bool
    /// The sound category the mix reads; see docs/skyrim/audio/sound-mix.md.
    public let soundCategory: FormID?
    /// Paused by the sound mix, as in a menu; the mix plays it again.
    public var mixPaused = false
    /// Whether the source started while a movie muted the audio; nil until the mix sees it.
    var startedUnderMovie: Bool?
    /// A loop told to finish the pass it is in and then end.
    public internal(set) var released = false
    /// The output model's distance curve, nil when the environment node attenuates.
    public let attenuation: AttenuationCurve?
    /// The curve's gain at the listener's distance, updated each tick.
    public var distanceGain: Float = 1
    public let node: AVAudioPlayerNode
    /// nil for buffer-backed sources; streamed sources own their decoder
    /// through this.
    public let streamer: AudioSourceStreamer?
    /// Engine playback clock at the moment this source started, which is what
    /// `playbackPosition(ofSource:)` subtracts from. Written by `adoptSource`
    /// rather than by `init`, because the clock belongs to the engine.
    public var startClockSeconds: Double = 0
    /// Where in the file this source started.
    let startOffsetSeconds: Double
    /// The file of a non-positional source, so `jumpSource(id:to:)` can start it again.
    var asset: AudioFileAsset?
    /// Set when a buffer source has played out. Without it a one-shot `.wav` stays in
    /// `sources`, which leaks with footsteps. Set on the main actor;
    /// read by `retireFinishedSources`.
    public var bufferFinished = false
    /// The buffer a looping source repeats, kept to start it again after an output change.
    var loopBuffer: AVAudioPCMBuffer?
    /// Fade multiplier in [0, 1], folded into the node volume on top of `gain`.
    /// Owned by WorldAudioEngineFades.swift (internal because that file is a
    /// satellite of this one).
    public var fadeGain: Float = 1
    /// Ramp in flight, or nil when the fade gain is holding steady. Also owned
    /// by WorldAudioEngineFades.swift.
    public var activeFade: GainFade?
    /// A one-shot buffer on a pooled node: ending it hands the node back.
    var returnsToPool = false
    /// Nonisolated snapshot read by one actor's LipSyncPlayback. Voice sources
    /// attach it after adoption; every other audio source leaves it nil.
    public var voiceClock: VoicePlaybackClock?
    /// The whole length of a voice line; nil when its file does not tell.
    var voiceSeconds: Double?
    /// Whose voice it is; only a voice line reads it.
    var standing = VoiceStanding()

    public var isPositional: Bool {
        routing == .positional
    }

    public init(
        id: Int,
        request: AudioPlayRequest,
        routing: AudioRouting,
        node: AVAudioPlayerNode,
        streamer: AudioSourceStreamer?
    ) {
        self.id = id
        name = request.name
        category = request.category
        self.routing = routing
        attenuation = request.outputModel?.attenuation
        let located = routing == .positional || attenuation != nil
        let position = located ? request.worldPosition : .zero
        worldPosition = position
        cell = CellCoordinate(containing: position)
        let speakers = routing == .nonPositional ? request.outputModel?.speakers : nil
        gain = request.gain * (speakers?.gain ?? 1)
        rate = request.rate
        loops = request.loops
        startOffsetSeconds = request.startSeconds
        soundCategory = request.soundCategory
        self.node = node
        self.streamer = streamer
    }
}

/// Everything a playback request needs, as one value (the 5-parameter limit
/// and call-site readability both want a struct here). `worldPosition` is
/// ignored by the non-positional path.
nonisolated public struct AudioPlayRequest: Sendable {
    public let name: String
    public let category: AudioCategory
    public let worldPosition: SIMD3<Float>
    public var gain: Float = 1
    /// The plain ratio the file plays at; see `SoundPlayback`.
    public var rate: Float = 1
    /// Continuous playback: the source restarts at the beginning instead of
    /// ending. Ambience beds and music tracks set this; one-shot effects do
    /// not.
    public var loops = false
    /// Where in the file a non-positional source starts.
    var startSeconds: Double = 0
    /// The SNDR's output model, nil for the engine defaults.
    public var outputModel: OutputModelProfile?
    /// The SNDR's `SNCT`; nil takes the category `category` maps to.
    public var soundCategory: FormID?
    /// A non-positional source that skips its category submix, so muting or turning
    /// down a category leaves it alone. A movie's sound plays like this.
    public var bypassesCategory = false

    /// Request for a source with no world position — music, ambience and other
    /// 2D material routed straight into a category submix.
    public static func nonPositional(
        name: String,
        category: AudioCategory,
        gain: Float = 1,
        loops: Bool = false
    ) -> AudioPlayRequest {
        AudioPlayRequest(
            name: name, category: category, worldPosition: .zero, gain: gain, loops: loops
        )
    }

    public init(
        name: String,
        category: AudioCategory,
        worldPosition: SIMD3<Float>,
        gain: Float = 1,
        loops: Bool = false,
        soundCategory: FormID? = nil
    ) {
        self.name = name
        self.category = category
        self.worldPosition = worldPosition
        self.gain = gain
        self.loops = loops
        self.soundCategory = soundCategory
    }
}

extension WorldAudioEngine {
    /// Starts a positional streamed source from framed `.xwm` bytes. Decode
    /// runs on the decode queue; this only builds and wires the player node.
    /// Returns the new source's id so the caller can retire exactly it later.
    @discardableResult
    func playPositional(fileData: Data, request: AudioPlayRequest) throws -> Int {
        guard isRunning else { throw AudioEngineError.notRunning }
        return try playPositional(asset: AudioFileAsset(data: fileData), request: request)
    }

    /// Starts a positional streamed source from an already-framed container.
    /// The voice path frames its own `.fuz` first and enters here, so a voice
    /// line and a positional `.xwm` effect share one code path from the player
    /// node down.
    @discardableResult
    public func playPositional(file: XWMFile, request: AudioPlayRequest) throws -> Int {
        guard isRunning else { throw AudioEngineError.notRunning }
        // Positional inputs must be mono: the environment node spatializes
        // mono and passes stereo through flat.
        let rate = try PlaybackRate(request.rate, routing: .positional)
        let format = try rate.format(sampleRate: Double(file.codec.sampleRate), channels: 1)
        let node = makePositionalNode(request: request, rate: rate, format: format)
        let streamer = AudioSourceStreamer(
            file: file,
            node: node,
            format: format,
            downmixToMono: file.codec.channelCount > 1,
            loops: request.loops,
            queue: decodeQueue
        )
        let source = ActiveAudioSource(
            id: takeSourceID(),
            request: request,
            routing: .positional,
            node: node,
            streamer: streamer
        )
        adoptSource(source)
        streamer.start()
        node.play()
        return source.id
    }

    /// Starts a positional source from an already-built PCM buffer. Test seam:
    /// the deterministic offline-render tests use this so no decoder or decode
    /// queue timing is involved. A looping request re-plays the buffer through
    /// the player node's own loop option.
    @discardableResult
    public func playPositional(buffer: AVAudioPCMBuffer, request: AudioPlayRequest) throws -> Int {
        guard isRunning else { throw AudioEngineError.notRunning }
        let rate = try PlaybackRate(request.rate, routing: .positional)
        let buffer = try rate.scaled(buffer)
        guard request.loops else { return playPooled(buffer, rate: rate, request: request) }
        let node = makePositionalNode(request: request, rate: rate, format: buffer.format)
        let source = ActiveAudioSource(
            id: takeSourceID(),
            request: request,
            routing: .positional,
            node: node,
            streamer: nil
        )
        adoptSource(source)
        schedule(buffer, on: node, for: source, loops: request.loops)
        node.play()
        return source.id
    }

    /// A one-shot positional buffer on a pooled node; see WorldAudioEngineNodePool.swift.
    private func playPooled(
        _ buffer: AVAudioPCMBuffer, rate: PlaybackRate, request: AudioPlayRequest
    ) -> Int {
        let id = takeSourceID()
        // By id: an interrupted buffer's handler must not end the node's next source.
        let node = startPooledBuffer(buffer, rate: rate, request: request) { [weak self] in
            Task { @MainActor in
                self?.sources.first { $0.id == id }?.bufferFinished = true
            }
        }
        let source = ActiveAudioSource(
            id: id, request: request, routing: .positional, node: node, streamer: nil
        )
        source.returnsToPool = true
        adoptSource(source)
        return id
    }

    /// Starts a non-positional streamed source from framed `.xwm` bytes: the
    /// file's own channel layout (no mono downmix), wired into the category
    /// submix instead of the environment node. This is the 2D-bed path — it
    /// never pans, never attenuates with distance, and is exempt from the
    /// cell purge.
    @discardableResult
    func playNonPositional(fileData: Data, request: AudioPlayRequest) throws -> Int {
        guard isRunning else { throw AudioEngineError.notRunning }
        return try playNonPositional(asset: AudioFileAsset(data: fileData), request: request)
    }

    /// Non-positional streaming from an already-framed container.
    @discardableResult
    public func playNonPositional(file: XWMFile, request: AudioPlayRequest) throws -> Int {
        guard isRunning else { throw AudioEngineError.notRunning }
        let format = try PlaybackRate(request.rate, routing: .nonPositional).format(
            sampleRate: Double(file.codec.sampleRate),
            channels: AVAudioChannelCount(file.codec.channelCount)
        )
        let node = try makeNonPositionalNode(request: request, format: format)
        let streamer = AudioSourceStreamer(
            file: file,
            node: node,
            format: format,
            downmixToMono: false,
            loops: request.loops,
            startPacket: file.packetIndex(atSeconds: request.startSeconds),
            queue: decodeQueue
        )
        let source = ActiveAudioSource(
            id: takeSourceID(),
            request: request,
            routing: .nonPositional,
            node: node,
            streamer: streamer
        )
        adoptSource(source)
        streamer.start()
        node.play()
        return source.id
    }

    /// Non-positional playback from an already-built PCM buffer. Test seam,
    /// mirroring `playPositional(buffer:request:)`.
    @discardableResult
    public func playNonPositional(
        buffer: AVAudioPCMBuffer,
        request: AudioPlayRequest
    ) throws -> Int {
        guard isRunning else { throw AudioEngineError.notRunning }
        let buffer = try PlaybackRate(request.rate, routing: .nonPositional).scaled(buffer)
        let node = try makeNonPositionalNode(request: request, format: buffer.format)
        let source = ActiveAudioSource(
            id: takeSourceID(),
            request: request,
            routing: .nonPositional,
            node: node,
            streamer: nil
        )
        adoptSource(source)
        schedule(buffer, on: node, for: source, loops: request.loops)
        node.play()
        return source.id
    }

    /// Schedules one buffer; a one-shot is retired once it plays out. The completion
    /// handler hops to the main actor. A looping source gets no handler.
    private func schedule(
        _ buffer: AVAudioPCMBuffer,
        on node: AVAudioPlayerNode,
        for source: ActiveAudioSource,
        loops: Bool
    ) {
        guard !loops else {
            source.loopBuffer = buffer
            node.scheduleBuffer(buffer, at: nil, options: .loops, completionHandler: nil)
            return
        }
        node.scheduleBuffer(buffer, at: nil, options: []) {
            Task { @MainActor in
                source.bufferFinished = true
            }
        }
    }

    func stopAllSources() {
        while let source = sources.first {
            stop(source)
        }
    }

    /// Stops one source by id. Returns true when a source was stopped. The sound
    /// director retires ambience beds this way without touching one-shot SFX.
    @discardableResult
    public func stopSource(id: Int) -> Bool {
        guard let source = sources.first(where: { $0.id == id }) else { return false }
        stop(source)
        return true
    }

    /// Moves a positional source, so a loop follows the actor that makes it.
    @discardableResult
    public func moveSource(id: Int, to worldPosition: SIMD3<Float>) -> Bool {
        guard
            let source = sources.first(where: { $0.id == id }),
            source.routing == .positional,
            worldPosition.x.isFinite, worldPosition.y.isFinite, worldPosition.z.isFinite
        else { return false }
        source.worldPosition = worldPosition
        source.cell = CellCoordinate(containing: worldPosition)
        let position = AudioSpace.listenerPosition(fromWorld: worldPosition)
        source.node.position = AVAudio3DPoint(x: position.x, y: position.y, z: position.z)
        return true
    }

    /// Lets a looping source finish its current pass, then end like a one-shot. A
    /// source that does not loop plays on. False when no source has the id.
    @discardableResult
    public func releaseSource(id: Int) -> Bool {
        guard let source = sources.first(where: { $0.id == id }) else { return false }
        guard source.loops else { return true }
        source.released = true
        if let streamer = source.streamer {
            streamer.requestRelease()
            return true
        }
        // A silent frame that interrupts at the loop point ends the loop there.
        let format = source.node.outputFormat(forBus: 0)
        guard let silence = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1) else {
            stop(source)
            return true
        }
        silence.frameLength = 1
        if let channels = unsafe silence.floatChannelData {
            for channel in 0 ..< Int(format.channelCount) {
                unsafe channels[channel][0] = 0
            }
        }
        source.node.scheduleBuffer(silence, at: nil, options: .interruptsAtLoop) {
            Task { @MainActor in
                source.bufferFinished = true
            }
        }
        return true
    }

    /// Detaches sources whose stream completed; called from the audio tick.
    /// `onSourceFinished` fires only here, so it means "played to the end", not
    /// stopped. Dialogue subtitles rely on that.
    public func retireFinishedSources(only: Set<Int>? = nil) {
        for source in sources
            where only?.contains(source.id) ?? true
            && (source.streamer?.isFinished == true || source.bufferFinished)
        {
            let id = source.id
            stop(source)
            onSourceFinished?(id)
        }
    }

    /// Stops sources bound to cells the world streamed away from (Chebyshev
    /// ring distance beyond `radius`). Non-positional sources have no
    /// meaningful cell, so they are exempt: music and ambience beds must
    /// survive the world streaming around them.
    public func purgeSources(fartherThan radius: Int32, fromCell center: CellCoordinate) {
        for source in sources where source.isPositional {
            let distance = max(
                abs(source.cell.x - center.x), abs(source.cell.y - center.y)
            )
            if distance > radius {
                stop(source)
            }
        }
    }

    /// Re-applies the node-level gain product to every player node. Folding the
    /// fade in here is what keeps a volume-slider move from stomping an
    /// in-flight ramp.
    func applyVolumesToSources() {
        for source in sources {
            applyVolume(to: source)
        }
    }

    /// Pushes one source's node gain. Category volume applies once: at the node for a
    /// positional source, at the submix otherwise. Master lives on the main mixer.
    /// `audibleVolume(for:)` applies mute and solo on both paths.
    public func applyVolume(to source: ActiveAudioSource) {
        let categoryFactor = source.isPositional ? audibleVolume(for: source.category) : 1
        source.node.volume = categoryFactor * source.gain * source.fadeGain * source.distanceGain
            * mixLevel(of: source).gain
    }

    /// Effective gain of one source as the listener hears it before distance
    /// attenuation: master x category x source x fade, where the category
    /// factor is zero while the category is muted or another one is soloed.
    public func effectiveGain(of source: ActiveAudioSource) -> Float {
        masterVolume * audibleVolume(for: source.category) * source.gain * source.fadeGain
            * mixLevel(of: source).gain
    }

    // MARK: - Internals

    func makePositionalNode(
        request: AudioPlayRequest,
        rate: PlaybackRate,
        format: AVAudioFormat
    ) -> AVAudioPlayerNode {
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: environment, format: format)
        // Equal-power panning is deterministic and cheap; HRTF waits for the
        // authored attenuation data.
        node.renderingAlgorithm = .equalPowerPanning
        configure(node, for: request, rate: rate)
        return node
    }

    func configure(
        _ node: AVAudioPlayerNode, for request: AudioPlayRequest, rate: PlaybackRate
    ) {
        node.rate = rate.node
        node.reverbBlend = request.outputModel?.reverbSend ?? 0
        let position = AudioSpace.listenerPosition(fromWorld: request.worldPosition)
        node.position = AVAudio3DPoint(x: position.x, y: position.y, z: position.z)
        node.volume = audibleVolume(for: request.category) * request.gain
    }

    /// Non-positional node: stereo (or whatever the material carries) straight
    /// into the category submix, with no 3D position and no rendering
    /// algorithm.
    private func makeNonPositionalNode(
        request: AudioPlayRequest,
        format: AVAudioFormat
    ) throws -> AVAudioPlayerNode {
        let target = request.bypassesCategory
            ? engine.mainMixerNode : categoryMixers[request.category]
        guard let mixer = target else {
            throw AudioEngineError.submixUnavailable
        }
        let node = AVAudioPlayerNode()
        engine.attach(node)
        engine.connect(node, to: mixer, format: format)
        // Category volume is the submix's job on this path; see applyVolume.
        let speakers = request.outputModel?.speakers
        node.volume = request.gain * (speakers?.gain ?? 1)
        node.pan = speakers?.pan ?? 0
        return node
    }

    private func adoptSource(_ source: ActiveAudioSource) {
        source.startClockSeconds = playbackClockSeconds
        sources.append(source)
        recordStart(of: source)
        updateDistanceGain(of: source)
    }

    private func takeSourceID() -> Int {
        defer { nextSourceID += 1 }
        return nextSourceID
    }

    private func stop(_ source: ActiveAudioSource) {
        source.voiceClock?.publish(nil)
        source.streamer?.requestStop()
        sources.removeAll { $0 === source }
        guard !source.returnsToPool else {
            recycle(source)
            return
        }
        source.node.stop()
        engine.detach(source.node)
    }
}
