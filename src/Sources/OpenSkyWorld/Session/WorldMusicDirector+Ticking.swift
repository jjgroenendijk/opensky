// What a playing music type does each update: loops, palette clocks, and the next track
// (docs/skyrim/audio/music.md#the-games-music-list).

import OpenSkyAudio
import OpenSkyFormatsCore

extension WorldMusicDirector {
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

    /// The voice after `seconds`, or nil when it ended.
    private func nextVoice(_ voice: MusicVoice, seconds: Float) -> MusicVoice? {
        switch voice {
        case let .loading(track, loops):
            return startVoice(for: track, loops: loops)
        case let .single(id, track, loop):
            guard isLive(id) else { return nil }
            return stepLoop(loop, source: id, track: track)
        case let .silence(remaining):
            guard remaining - seconds > 0 else { return nil }
            return .silence(remaining: remaining - seconds)
        case let .palette(palette):
            return nextPalette(palette, seconds: seconds)
        case .none:
            return voice
        }
    }

    private func nextPalette(_ palette: PaletteVoice, seconds: Float) -> MusicVoice? {
        var palette = palette
        switch palette.run.advance(by: seconds) {
        case .done:
            return nil
        case let .fadeOut(fade):
            release(palette.layers, overSeconds: fade)
            palette.layers = palette.layers.map { _ in .none }
        case .playing:
            palette.layers = palette.layers.map { nextVoice($0, seconds: seconds) ?? .none }
            fillLayers(&palette)
        }
        return .palette(palette)
    }

    /// `LNAM`: near the loop end the track goes back to the loop begin.
    private func stepLoop(
        _ loop: MusicLoop?, source id: Int, track: PlayableMusicTrack
    ) -> MusicVoice {
        guard
            var loop, let position = engine.playbackPosition(ofSource: id),
            loop.jumps(at: position)
        else { return .single(id: id, track: track, loop: loop) }
        let moved: Int? = attempt { try engine.jumpSource(id: id, to: loop.beginSeconds) }
        return .single(id: moved ?? id, track: track, loop: loop)
    }

    /// The next track when the current one ends.
    func advancePlaylist() {
        guard let current = playing else { return }
        let selection = current.selection
        // A special moment plays one selection, whatever its flags say.
        if selection.advance == .stopAfterOne || selection.state == .special {
            playing = nil
            if let index = listEntries.firstIndex(where: { $0.selection == selection }) {
                listEntries.remove(at: index)
                refreshTop()
            }
        } else if
            case let .single(_, track, _) = current.voice, loopsInEngine(track, of: selection)
        {
            // The engine loops it, so its end means the source was stopped.
            playing = nil
        } else {
            playNext()
        }
    }
}
