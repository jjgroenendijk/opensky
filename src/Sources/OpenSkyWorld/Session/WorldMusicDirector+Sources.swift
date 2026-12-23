// Pausing, special moments, and starting one music file as a source
// (docs/skyrim/audio/music.md).

import Foundation
public import OpenSkyAudio
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface

extension WorldMusicDirector {
    /// Fades the music out and holds it until every pause has ended; the top type then
    /// plays again. A movie that mutes music pauses it.
    public func pauseMusic() {
        pauses += 1
        if pauses == 1 {
            stopEverything(overSeconds: Self.pauseFadeSeconds)
        }
    }

    public func resumeMusic() {
        guard pauses > 0 else { return }
        pauses -= 1
        if pauses == 0 {
            refreshTop(force: true)
        }
    }

    /// Adds the default objects' music for `kind` to the list. It plays one selection,
    /// then leaves the list.
    @discardableResult
    public func playSpecialMusic(_ kind: SpecialMusic) -> MusicRefusal? {
        guard let musicStore else {
            lastMusicRefusal = .noMusicData
            return lastMusicRefusal
        }
        guard let id = musicStore.specialMusic[kind] else {
            lastMusicRefusal = .noSpecialMusic(kind.rawValue)
            return lastMusicRefusal
        }
        return playMoment(id, musicStore: musicStore)
    }

    /// Plays the discovery music for a map marker of `TNAM` type `markerType` once, as
    /// `playSpecialMusic` does. The game finds the type by editor ID.
    @discardableResult
    public func playDiscoveryMusic(markerType: UInt8) -> MusicRefusal? {
        guard let musicStore else {
            lastMusicRefusal = .noMusicData
            return lastMusicRefusal
        }
        let name = DiscoveryMusic.editorID(markerType: markerType)
        guard let id = musicStore.musicTypes.values.first(where: { $0.editorID == name })?.formID
        else {
            lastMusicRefusal = .unknownMusicType(name)
            return lastMusicRefusal
        }
        return playMoment(id, musicStore: musicStore)
    }

    private func playMoment(_ id: FormID, musicStore: MusicRecordStore) -> MusicRefusal? {
        let selection = MusicSelection.resolve(musicType: id, musicStore: musicStore)
            .labelled(.special)
        guard !selection.isSilent else {
            lastMusicRefusal = .noPlayableTrack(id)
            return lastMusicRefusal
        }
        return addToList(MusicListEntry(kind: .special, selection: selection))
    }

    /// Adds an entry to the list. A "Does Not Queue" type that does not beat the top
    /// entry is dropped, which is not a failure.
    func addToList(_ entry: MusicListEntry) -> MusicRefusal? {
        let selection = entry.selection
        guard MusicPlayRules.admits(
            priority: selection.priority, doesNotQueue: selection.doesNotQueue,
            topPriority: topPriority
        ) else { return nil }
        listEntries.append(entry)
        refreshTop()
        return nil
    }

    /// Removes the entries of `kind` and plays the new top.
    func removeFromList(_ kind: MusicListEntry.Kind) {
        guard let index = listEntries.lastIndex(where: { $0.kind == kind }) else { return }
        listEntries.remove(at: index)
        refreshTop()
    }

    /// The default objects' battle music; else the first MUSC whose editor id follows
    /// the combat naming convention, by FormID so the choice is the same on every run.
    static func combatMusicType(in store: MusicRecordStore) -> FormID? {
        if let battle = store.specialMusic[.battle], store.musicType(battle) != nil {
            return battle
        }
        return store.musicTypes.values
            .filter {
                $0.editorID?.lowercased().hasPrefix(MusicSelection.combatEditorIDPrefix) == true
            }
            .min { $0.formID.rawValue < $1.formID.rawValue }?
            .formID
    }

    /// Starts one file as a non-positional music source at full volume. A failure
    /// sets `lastMusicError`. The source is named after the file that loaded.
    func startSource(for track: PlayableMusicTrack, loops: Bool) -> TrackStart {
        guard let path = track.path else { return .failed }
        do {
            guard let file = try loadTrack(path) else { return .waiting }
            let id = try engine.playNonPositional(
                asset: file.asset,
                request: .nonPositional(
                    name: file.name, category: .music, gain: 1, loops: loops
                )
            )
            return .started(id)
        } catch {
            let refusal = MusicRefusal.trackFailed(
                path: path, reason: String(describing: error)
            )
            lastMusicRefusal = refusal
            let reason = refusal.text
            Self.logger.warning("[WARNING] music start failed: \(reason, privacy: .public)")
            return .failed
        }
    }

    private func loadTrack(_ path: String) throws -> MusicTrackAsset? {
        do {
            return try loadedTrack(path)
        } catch {
            failedPaths.insert(path)
            throw error
        }
    }

    /// The track when it is loaded, nil while it loads. A started track is forgotten,
    /// because a music file is large and plays for minutes.
    private func loadedTrack(_ path: String) throws -> MusicTrackAsset? {
        switch trackSource {
        case let .immediate(load):
            let file = try MusicRecordStore.loadAudioFile(at: path, load: load)
            return try MusicTrackAsset(name: file.key, asset: AudioFileAsset(data: file.data))
        case let .loader(loader):
            switch loader.state(of: path) {
            case .loading: return nil
            case let .failed(failure): throw failure
            case let .ready(file):
                loader.evict { $0 == path }
                return file
            }
        }
    }
}

enum TrackStart {
    case started(Int)
    case waiting
    case failed
}
