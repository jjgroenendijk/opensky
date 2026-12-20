// What sounds for a music type: one track, a silence, or a palette's layers, and how a
// track loops and stops (docs/skyrim/audio/music.md#the-games-music-list).

import Foundation
import OpenSkyAudio
import OpenSkyFormatsCore

/// The type that sounds, or one a ducking type lowered.
struct PlayingMusic {
    let selection: MusicSelection
    var trackIndex: Int
    var voice: MusicVoice
    var elapsedSeconds: Float = 0
    /// False while ducked: the game updates only the type on top.
    var tracking = true

    var sourceIDs: [Int] {
        voice.sourceIDs
    }

    /// Only a single track is ducked; a palette or a silence ignores it.
    var duckableSourceIDs: [Int] {
        if case let .single(id, _, _) = voice { [id] } else { [] }
    }
}

enum MusicVoice {
    case single(id: Int, track: PlayableMusicTrack, loop: MusicLoop?)
    case loading(PlayableMusicTrack)
    case silence(remaining: Float)
    case palette(MusicPaletteRun, layers: [LayerVoice])
    case none

    var sourceIDs: [Int] {
        switch self {
        case let .single(id, _, _): [id]
        case let .palette(_, layers): layers.compactMap(\.sourceID)
        case .loading, .silence, .none: []
        }
    }
}

enum LayerVoice {
    case idle
    case source(Int)
    case loading(PlayableMusicTrack)
    case silence(Float)

    var sourceID: Int? {
        if case let .source(id) = self { id } else { nil }
    }
}

/// A stopped type that has not reported done yet.
enum OutgoingMusic {
    /// Waits for the cue point, then fades to the finale.
    case cueStop(id: Int, cue: Double, finale: String)
    /// Plays to its end: no cue point was left.
    case playsToEnd(id: Int)
    /// The main file fades out; the finale plays on by itself.
    case finale(mainID: Int)
    /// The children fade, but the palette is done only at `FLTV`.
    case palette(MusicPaletteRun, sourceIDs: [Int])

    var sourceIDs: [Int] {
        switch self {
        case let .cueStop(id, _, _), let .playsToEnd(id), let .finale(id): [id]
        case let .palette(_, ids): ids
        }
    }
}

extension WorldMusicDirector {
    var ownedSourceIDs: Set<Int> {
        let entries = ducked + [playing].compactMap(\.self)
        return Set(retiringSourceIDs + entries.flatMap(\.sourceIDs) + outgoing.flatMap(\.sourceIDs))
    }

    // MARK: - Starting

    /// The first track: in play order for a cycling type, else a random pick.
    func pickFirst(_ selection: MusicSelection) -> Int {
        guard selection.advance != .cycle, selection.tracks.count > 1 else { return 0 }
        return randomIndex(count: selection.tracks.count, excluding: nil)
    }

    func randomIndex(count: Int, excluding current: Int?) -> Int {
        var choices = Array(0 ..< count)
        if count > 1, let current {
            choices.removeAll { $0 == current }
        }
        var generator = SplitMix64(seed: pickSeed)
        pickSeed = generator.next()
        return choices[Int(generator.next(upperBound: UInt64(choices.count)))]
    }

    /// Starts the track at `index` at full volume: the game's new music has no fade-in.
    /// A track whose file will not load is skipped for the next one.
    func startTrack(_ index: Int) {
        let selection = desiredSelection
        let tracks = selection.tracks
        guard !tracks.isEmpty else {
            playing = nil
            return
        }
        for offset in 0 ..< tracks.count {
            let candidate = (index + offset) % tracks.count
            let track = tracks[candidate]
            guard let voice = startVoice(for: track, selection: selection) else { continue }
            playing = PlayingMusic(selection: selection, trackIndex: candidate, voice: voice)
            lastMusicRefusal = nil
            return
        }
        playing = nil
    }

    private func startVoice(
        for track: PlayableMusicTrack, selection: MusicSelection
    ) -> MusicVoice? {
        if let seconds = track.silenceSeconds {
            return .silence(remaining: seconds)
        }
        if let palette = track.palette {
            var run = MusicPaletteRun(palette: palette, seed: pickSeed)
            pickSeed &+= 1
            var layers = [LayerVoice](repeating: .idle, count: palette.layers.count)
            fillLayers(&layers, run: &run)
            return .palette(run, layers: layers)
        }
        let loops = selection.tracks.count == 1 && selection.advance == .repeatCurrent
            && track.loop == nil && selection.state != .special
        switch startSource(for: track, loops: loops) {
        case let .started(id): return .single(id: id, track: track, loop: track.loop)
        case .waiting: return .loading(track)
        case .failed: return nil
        }
    }

    /// Each idle layer picks its next child.
    private func fillLayers(_ layers: inout [LayerVoice], run: inout MusicPaletteRun) {
        for layer in layers.indices {
            switch layers[layer] {
            case .idle:
                guard let child = run.pick(layer: layer) else { continue }
                layers[layer] = layerVoice(for: child)
            case let .loading(child):
                layers[layer] = layerVoice(for: child)
            case .source, .silence:
                continue
            }
        }
    }

    private func layerVoice(for child: PlayableMusicTrack) -> LayerVoice {
        if let seconds = child.silenceSeconds {
            return .silence(seconds)
        }
        switch startSource(for: child, loops: false) {
        case let .started(id): return .source(id)
        case .waiting: return .loading(child)
        case .failed: return .idle
        }
    }

    // MARK: - Ticking

    func tickPlaying(deltaTime: Float) {
        guard var current = playing, current.tracking else { return }
        let seconds = max(deltaTime, 0)
        current.elapsedSeconds += seconds
        let next = nextVoice(current.voice, seconds: seconds)
        if let next {
            current.voice = next
        }
        playing = current
        if next == nil {
            advancePlaylist()
        }
    }

    /// The voice after `seconds`, or nil when the selection ended and the playlist moves on.
    private func nextVoice(_ voice: MusicVoice, seconds: Float) -> MusicVoice? {
        switch voice {
        case let .loading(track):
            switch startSource(for: track, loops: false) {
            case let .started(id): return .single(id: id, track: track, loop: track.loop)
            case .waiting: return voice
            case .failed: return nil
            }
        case let .single(id, track, loop):
            guard isLive(id) else { return nil }
            return stepLoop(loop, source: id, track: track)
        case let .silence(remaining):
            guard remaining - seconds > 0 else { return nil }
            return .silence(remaining: remaining - seconds)
        case let .palette(run, layers):
            return nextPalette(run, layers: layers, seconds: seconds)
        case .none:
            return voice
        }
    }

    private func nextPalette(
        _ run: MusicPaletteRun, layers: [LayerVoice], seconds: Float
    ) -> MusicVoice? {
        var run = run
        var layers = layers
        switch run.advance(by: seconds) {
        case .done:
            layers.compactMap(\.sourceID).forEach { retire($0, overSeconds: 0) }
            return nil
        case let .fadeOut(fade):
            layers.compactMap(\.sourceID).forEach { retire($0, overSeconds: fade) }
            layers = layers.map { _ in .idle }
        case .playing:
            layers = layers.map { layer in tickLayer(layer, seconds: seconds) }
            fillLayers(&layers, run: &run)
        }
        return .palette(run, layers: layers)
    }

    private func tickLayer(_ layer: LayerVoice, seconds: Float) -> LayerVoice {
        switch layer {
        case let .source(id): isLive(id) ? layer : .idle
        case let .silence(left): left - seconds > 0 ? .silence(left - seconds) : .idle
        case .idle, .loading: layer
        }
    }

    /// `LNAM`: near the loop end the track starts again from the loop begin. Only a loop
    /// from the start can jump, since a stream cannot seek.
    private func stepLoop(
        _ loop: MusicLoop?, source id: Int, track: PlayableMusicTrack
    ) -> MusicVoice {
        guard
            var loop, loop.beginSeconds == 0,
            let position = engine.playbackPosition(ofSource: id), loop.jumps(at: position)
        else { return .single(id: id, track: track, loop: loop) }
        engine.stopSource(id: id)
        guard case let .started(fresh) = startSource(for: track, loops: false) else {
            return .none
        }
        return .single(id: fresh, track: track, loop: loop)
    }

    /// The next track when the current one ends.
    func advancePlaylist() {
        guard let current = playing else { return }
        let selection = current.selection
        // A special moment plays one selection, whatever its flags say.
        let advance = selection.state == .special ? .stopAfterOne : selection.advance
        switch advance {
        case .stopAfterOne:
            playing = nil
            if let index = listEntries.firstIndex(where: { $0.selection == selection }) {
                listEntries.remove(at: index)
                refreshTop()
            }
        case .cycle:
            startTrack((current.trackIndex + 1) % max(selection.tracks.count, 1))
        case .repeatCurrent:
            // One track loops in the engine, so its end means the source was stopped.
            let count = selection.tracks.count
            guard count > 1 else {
                playing = nil
                return
            }
            startTrack(randomIndex(count: count, excluding: current.trackIndex))
        }
    }

    // MARK: - Stopping

    /// The normal stop: a cue point and finale, a palette's own clock, or a fade over
    /// `fade` seconds (the outgoing type's `WNAM`, at least 4 s).
    func stop(_ music: PlayingMusic, overSeconds fade: Float) {
        switch music.voice {
        case let .single(id, track, _):
            guard !track.cuePoints.isEmpty, let finale = track.finalePath else {
                retire(id, overSeconds: fade)
                return
            }
            let position = engine.playbackPosition(ofSource: id) ?? 0
            if let cue = MusicPlayRules.nextCuePoint(after: position, cuePoints: track.cuePoints) {
                outgoing.append(.cueStop(id: id, cue: cue, finale: finale))
            } else {
                outgoing.append(.playsToEnd(id: id))
            }
        case .palette(var run, let layers):
            let ids = layers.compactMap(\.sourceID)
            let childFade = run.requestStop() ?? 0
            ids.forEach { retire($0, overSeconds: childFade) }
            outgoing.append(.palette(run, sourceIDs: []))
        case .loading, .silence, .none:
            break
        }
    }

    func tickOutgoing(deltaTime: Float) {
        outgoing = outgoing.compactMap { item in
            switch item {
            case let .cueStop(id, cue, finale):
                guard isLive(id) else { return nil }
                let position = engine.playbackPosition(ofSource: id) ?? 0
                guard position >= cue - MusicPlayRules.windowSeconds else { return item }
                retire(id, overSeconds: MusicPlayRules.finaleFadeOutSeconds)
                startFinale(finale)
                return .finale(mainID: id)
            case let .playsToEnd(id), let .finale(id):
                return isLive(id) ? item : nil
            case .palette(var run, let ids):
                if case .done = run.advance(by: deltaTime) {
                    return nil
                }
                return .palette(run, sourceIDs: ids)
            }
        }
    }

    private func startFinale(_ path: String) {
        let track = PlayableMusicTrack(editorID: nil, path: path)
        guard case let .started(id) = startSource(for: track, loops: false) else { return }
        engine.fadeSource(id: id, to: 0, overSeconds: 0)
        engine.fadeSource(id: id, to: 1, overSeconds: MusicPlayRules.finaleFadeInSeconds)
        retiringSourceIDs.append(id)
    }

    func isLive(_ id: Int) -> Bool {
        engine.sources.contains { $0.id == id }
    }

    /// Fades a source out and hands it to the engine to retire at the end of the ramp.
    func retire(_ id: Int, overSeconds duration: Float) {
        engine.fadeOutAndStopSource(id: id, overSeconds: duration)
        retiringSourceIDs.append(id)
    }

    /// Forgets ids the engine has already dropped.
    func pruneRetiringSources() {
        let live = Set(engine.sources.map(\.id))
        retiringSourceIDs.removeAll { !live.contains($0) }
    }
}
