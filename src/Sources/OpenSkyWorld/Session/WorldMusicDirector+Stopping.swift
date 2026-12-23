// How music stops: cue points and finales, a palette's own clock, or a fade
// (docs/skyrim/audio/music.md#stops-finales-and-loops).

import OpenSkyAudio
import OpenSkyFormatsCore

/// A stopped type that has not reported done yet.
enum OutgoingMusic {
    /// Waits for the cue point, then fades to the finale or jumps to the last cue point.
    case cueStop(id: Int, cue: Double, track: PlayableMusicTrack)
    /// Plays to its end: no cue point was left.
    case playsToEnd(id: Int)
    /// The main file fades out; the finale plays on by itself.
    case finale(mainID: Int)
    /// The children fade, but the palette is done only at `FLTV`.
    case palette(MusicPaletteRun)

    var sourceIDs: [Int] {
        switch self {
        case let .cueStop(id, _, _), let .playsToEnd(id), let .finale(id): [id]
        case .palette: []
        }
    }
}

extension WorldMusicDirector {
    /// The normal stop: a cue point, a palette's own clock, or a fade over `fade` seconds
    /// (the outgoing type's `WNAM`, at least 4 s).
    func stop(_ music: PlayingMusic, overSeconds fade: Float) {
        switch music.voice {
        case let .single(id, track, _):
            guard !track.cuePoints.isEmpty else {
                retire(id, overSeconds: fade)
                return
            }
            let position = engine.playbackPosition(ofSource: id) ?? 0
            if let cue = MusicPlayRules.nextCuePoint(after: position, cuePoints: track.cuePoints) {
                outgoing.append(.cueStop(id: id, cue: cue, track: track))
            } else {
                outgoing.append(.playsToEnd(id: id))
            }
        case let .palette(palette):
            var run = palette.run
            if let childFade = run.requestStop() {
                release(palette.layers, overSeconds: childFade)
            }
            outgoing.append(.palette(run))
        case .loading, .silence, .none:
            break
        }
    }

    /// A stopping palette lets its children go with one fade, those of a child palette
    /// too. A child with cue points gets no more updates, so it plays to its end.
    func release(_ voices: [MusicVoice], overSeconds fade: Float) {
        for voice in voices {
            switch voice {
            case let .single(id, track, _):
                if track.cuePoints.isEmpty {
                    retire(id, overSeconds: max(fade, MusicPlayRules.shortestFadeSeconds))
                } else {
                    retiringSourceIDs.append(id)
                }
            case let .palette(child): release(child.layers, overSeconds: fade)
            case .loading, .silence, .none: break
            }
        }
    }

    func tickOutgoing(deltaTime: Float) {
        outgoing = outgoing.compactMap { item in
            switch item {
            case let .cueStop(id, cue, track):
                guard isLive(id) else { return nil }
                let position = engine.playbackPosition(ofSource: id) ?? 0
                guard position >= cue - MusicPlayRules.windowSeconds else { return item }
                return stopAtCue(cue, source: id, track: track)
            case let .playsToEnd(id), let .finale(id):
                return isLive(id) ? item : nil
            case var .palette(run):
                if case .done = run.advance(by: deltaTime) {
                    return nil
                }
                return .palette(run)
            }
        }
    }

    private func stopAtCue(
        _ cue: Double, source id: Int, track: PlayableMusicTrack
    ) -> OutgoingMusic {
        if let finale = track.finalePath {
            retire(id, overSeconds: MusicPlayRules.finaleFadeOutSeconds)
            pendingFinales.append(PlayableMusicTrack(editorID: nil, path: finale))
            startFinales()
            return .finale(mainID: id)
        }
        guard let last = track.cuePoints.max().map(Double.init), last > cue else {
            return .playsToEnd(id: id)
        }
        let moved: Int? = attempt { try engine.jumpSource(id: id, to: last) }
        return .playsToEnd(id: moved ?? id)
    }

    /// Starts each finale whose file has loaded.
    func startFinales() {
        pendingFinales.removeAll { finale in
            switch startSource(for: finale, loops: false) {
            case .waiting: return false
            case .failed: return true
            case let .started(id):
                engine.fadeSource(id: id, to: MusicPlayRules.quietGain, overSeconds: 0)
                engine.fadeSource(
                    id: id, to: 1, overSeconds: MusicPlayRules.finaleFadeInSeconds,
                    curve: .decibels
                )
                retiringSourceIDs.append(id)
                return true
            }
        }
    }

    /// Fades a source out and hands it to the engine to retire at the end of the ramp.
    func retire(_ id: Int, overSeconds duration: Float) {
        engine.fadeOutAndStopSource(id: id, overSeconds: duration, curve: .decibels)
        if !retiringSourceIDs.contains(id) {
            retiringSourceIDs.append(id)
        }
    }

    /// Forgets ids the engine has already dropped.
    func pruneRetiringSources() {
        let live = Set(engine.sources.map(\.id))
        retiringSourceIDs.removeAll { !live.contains($0) }
    }
}
