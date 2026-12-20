// Combat music: the battle music type joins the priority list while combat music is
// wanted. See docs/skyrim/audio/music.md#combat-music.

import OpenSkyAudio
public import OpenSkyWorldInterface

extension WorldMusicDirector {
    /// Adds the battle music type to the list, or removes it. On top, it ducks the
    /// playing track; removed, its track stops by cue point and finale.
    /// - Returns: nil on success, or a short reason the list did not change.
    @discardableResult
    public func setCombatActive(_ active: Bool) -> MusicRefusal? {
        guard active else {
            removeFromList(.combat)
            return nil
        }
        guard !isCombatMusicActive else { return nil }
        guard let musicStore else {
            lastMusicRefusal = .noMusicData
            return lastMusicRefusal
        }
        guard let combat = Self.combatMusicType(in: musicStore) else {
            lastMusicRefusal = .noCombatMusicType
            return lastMusicRefusal
        }
        let selection = MusicSelection
            .resolve(musicType: combat, musicStore: musicStore)
            .labelled(.combat)
        guard !selection.isSilent else {
            lastMusicRefusal = .noPlayableCombatTrack
            return lastMusicRefusal
        }
        lastMusicRefusal = nil
        return addToList(MusicListEntry(kind: .combat, selection: selection))
    }

    /// Whether the battle music type is in the list.
    public var isCombatMusicActive: Bool {
        listEntries.contains { $0.kind == .combat }
    }
}
