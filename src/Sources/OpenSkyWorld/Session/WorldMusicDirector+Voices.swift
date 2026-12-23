// What sounds for a music type: one track, a silence, or a palette's layers, and how the
// next one starts (docs/skyrim/audio/music.md#playlists).

import Foundation
import OpenSkyAudio
import OpenSkyFormatsCore
import OpenSkyFormatsESM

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
    case loading(PlayableMusicTrack, loops: Bool)
    case silence(remaining: Float)
    case palette(PaletteVoice)
    /// A palette layer with nothing to play now.
    case none

    var sourceIDs: [Int] {
        switch self {
        case let .single(id, _, _): [id]
        case let .palette(palette): palette.layers.flatMap(\.sourceIDs)
        case .loading, .silence, .none: []
        }
    }

    /// Time a palette spends below a ducking type, where it gets no updates.
    mutating func passTime(_ seconds: Float) {
        guard case var .palette(palette) = self else { return }
        palette.run.passTime(seconds)
        for layer in palette.layers.indices {
            palette.layers[layer].passTime(seconds)
        }
        self = .palette(palette)
    }
}

/// A palette that plays, with its own clock. A layer can hold a palette again.
struct PaletteVoice {
    /// This palette's `MUST` and those it plays inside. The game would start a palette
    /// that names one of them without end, so such a child is never picked.
    let chain: [FormID]
    var run: MusicPaletteRun
    var layers: [MusicVoice]
}

extension WorldMusicDirector {
    var ownedSourceIDs: Set<Int> {
        let entries = ducked + [playing].compactMap(\.self)
        return Set(retiringSourceIDs + entries.flatMap(\.sourceIDs) + outgoing.flatMap(\.sourceIDs))
    }

    /// Plays the type's next track at full volume: the game's new music has no fade-in.
    /// A type that finds none stays silent on top. `starting` marks a start from the list.
    func playNext(starting: Bool = false) {
        playing = nil
        let selection = desiredSelection
        guard let type = selection.musicType else { return }
        var memory = pickMemories[type] ?? MusicPickMemory()
        defer { pickMemories[type] = memory }
        if starting {
            memory.start(selection, using: &generator)
        }
        for _ in selection.tracks {
            let next = memory.pick(from: selection, using: &generator) { canPlay($0) }
            guard let next else { return }
            let track = selection.tracks[next]
            let loops = loopsInEngine(track, of: selection)
            guard let voice = startVoice(for: track, loops: loops) else { continue }
            playing = PlayingMusic(selection: selection, trackIndex: next, voice: voice)
            lastMusicRefusal = nil
            return
        }
    }

    /// A lone track that is picked again whatever happens repeats without a gap.
    func loopsInEngine(_ track: PlayableMusicTrack, of selection: MusicSelection) -> Bool {
        selection.tracks.count == 1 && selection.advance == .repeatCurrent
            && selection.state != .special && track.palette == nil && track.silenceSeconds == nil
            && track.loop == nil && track.cuePoints.isEmpty && track.conditions.isEmpty
    }

    func canPlay(_ track: PlayableMusicTrack) -> Bool {
        if let path = track.path, failedPaths.contains(path) {
            return false
        }
        return track.conditions.isEmpty || conditionsPass(track.conditions)
    }

    func startVoice(
        for track: PlayableMusicTrack, loops: Bool = false, inside chain: [FormID] = []
    ) -> MusicVoice? {
        if let seconds = track.silenceSeconds {
            return .silence(remaining: seconds)
        }
        if let palette = track.palette {
            let run = MusicPaletteRun(
                palette: palette, seed: generator.next(),
                lastPicks: track.formID.flatMap { lastPaletteChildren[$0] } ?? []
            )
            var voice = PaletteVoice(
                chain: [track.formID].compactMap(\.self) + chain, run: run,
                layers: palette.layers.map { _ in .none }
            )
            fillLayers(&voice)
            return .palette(voice)
        }
        switch startSource(for: track, loops: loops) {
        case let .started(id): return .single(id: id, track: track, loop: track.loop)
        case .waiting: return .loading(track, loops: loops)
        case .failed: return nil
        }
    }

    /// Each silent layer picks its next child.
    func fillLayers(_ palette: inout PaletteVoice) {
        guard let musicStore else { return }
        let chain = palette.chain
        for layer in palette.layers.indices {
            guard case .none = palette.layers[layer] else { continue }
            let child = palette.run.pick(layer: layer) { id in
                !chain.contains(id)
                    && MusicSelection.playableTrack(id, in: musicStore).map(canPlay) == true
            }
            guard
                let child, let track = MusicSelection.playableTrack(child, in: musicStore)
            else { continue }
            palette.layers[layer] = startVoice(for: track, inside: chain) ?? .none
        }
        if let id = chain.first {
            lastPaletteChildren[id] = palette.run.lastPicks
        }
    }

    func isLive(_ id: Int) -> Bool {
        engine.sources.contains { $0.id == id }
    }
}
