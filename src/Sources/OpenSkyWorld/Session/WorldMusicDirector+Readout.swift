// The music director's readout for `state music`.

import OpenSkyAudio
public import OpenSkyWorldInterface

extension WorldMusicDirector {
    public var readout: MusicReadout {
        var music = MusicReadout()
        music.musicType = desiredSelection.displayName
        music.musicTypeFormID = desiredSelection.musicType
        music.state = desiredSelection.state.displayName
        music.trackPath = currentTrackName
        music.trackIndex = trackIndex
        music.trackCount = desiredSelection.tracks.count
        music.elapsedSeconds = currentTrackElapsedSeconds
        music.paused = pauses > 0
        music.combat = isCombatMusicActive
        music.interruptedBySpecial = desiredSelection.state == .special
            ? ducked.last?.selection.displayName : nil
        music.scriptedMusic = scriptedMusic
        music.enabled = musicEnabled
        music.refusal = lastMusicError
        music.duckedTypes = ducked.map(\.selection.displayName)
        music.layerTracks = playing?.sourceIDs.compactMap { id in
            engine.sources.first { $0.id == id }?.name
        } ?? []
        music.stoppingTracks = outgoing.count
        return music
    }
}
