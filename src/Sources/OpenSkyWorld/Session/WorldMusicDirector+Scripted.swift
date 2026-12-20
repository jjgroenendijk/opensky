// Scripts' music: `MusicType.Add` and `Remove` put music types in the game's priority
// list over the cell's music. See docs/skyrim/audio/music.md#scripted-music.

import Foundation
import OpenSkyAudio
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

extension WorldMusicDirector {
    /// `MusicType.Add`: the type joins the list. Adding it again adds a second copy.
    /// Returns nil on success or a short failure reason.
    @discardableResult
    public func addScriptedMusic(_ id: FormID) -> MusicRefusal? {
        guard let musicStore else {
            lastMusicRefusal = .noMusicData
            return lastMusicRefusal
        }
        let selection = MusicSelection.resolve(musicType: id, musicStore: musicStore)
        guard !selection.isSilent else {
            lastMusicRefusal = .noPlayableTrack(id)
            return lastMusicRefusal
        }
        return addToList(MusicListEntry(kind: .scripted(id), selection: selection))
    }

    /// An interface sound name that is no sound but names a `MUSC`, matched without case:
    /// the type joins the list as `MusicType.Add` does. False when no music type has that
    /// name or it cannot play. See docs/skyrim/formats/sound.md#soun.
    @discardableResult
    public func addInterfaceMusic(named name: String) -> Bool {
        let match = musicStore?.musicTypes.values
            .filter { $0.editorID?.caseInsensitiveCompare(name) == .orderedSame }
            .min { $0.formID.rawValue < $1.formID.rawValue }
        guard let match else { return false }
        return addScriptedMusic(match.formID) == nil
    }

    /// `MusicType.Remove`: the list's next top plays, or the cell's music when none is left.
    public func removeScriptedMusic(_ id: FormID) {
        removeFromList(.scripted(id))
    }

    /// The scripted type that sounds, when one is on top of the list.
    public var playingScriptedMusic: FormID? {
        listEntries.first { $0.selection == desiredSelection }.flatMap { entry in
            if case let .scripted(id) = entry.kind { id } else { nil }
        }
    }
}
