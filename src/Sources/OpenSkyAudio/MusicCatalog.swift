// Music playlist selection: pure value logic over MUSC and MUST records that
// turns a listener context into a playlist plus the advance and crossfade policy.
// Precedence: CELL.XCMO -> LCTN.NAM1 -> first REGN.RDMO of the cell's XCLR
// regions -> WRLD.ZNAM. The exploration, town, and interior states are derived, not
// authored (docs/skyrim/audio/music.md).

import Foundation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData

/// Where the listener is, expressed as the only fields music selection reads.
/// The streamer emits a fresh value whenever the center cell changes (exterior
/// recenter, interior enter/exit).
nonisolated public struct MusicContext: Equatable, Sendable {
    public let isInterior: Bool
    /// CELL.XCMO override; nil when the cell authors none.
    public let cellMusicType: FormID?
    /// LCTN.NAM1 of the cell's location; nil when it has none.
    public let locationMusicType: FormID?
    /// XCLR REGN FormIDs for the exterior center cell; empty for interiors.
    public let regions: [FormID]
    /// WRLD.ZNAM of the owning worldspace; nil for interiors and worldspaces
    /// without one.
    public let worldspaceMusicType: FormID?
    /// Stable identity of the cell the context came from (interior CELL FormID
    /// or the packed exterior grid coordinate). Only feeds the deterministic
    /// track pick, so two cells sharing a playlist do not always open on the
    /// same track.
    public let cellIdentity: UInt32

    public static let empty = MusicContext(
        isInterior: false,
        cellMusicType: nil,
        locationMusicType: nil,
        regions: [],
        worldspaceMusicType: nil,
        cellIdentity: 0
    )

    /// Reproducible seed for the track ordering. Deliberately hand-rolled
    /// (FNV-1a over the fields) because `Hasher` is seeded per process, which
    /// would make the "random" pick differ between two runs of the same scene.
    public var seed: UInt64 {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        func mix(_ value: UInt64) {
            var remaining = value
            for _ in 0 ..< 8 {
                hash ^= remaining & 0xFF
                hash &*= 0x0000_0100_0000_01B3
                remaining >>= 8
            }
        }
        mix(isInterior ? 1 : 0)
        mix(UInt64(cellMusicType?.rawValue ?? 0))
        mix(UInt64(worldspaceMusicType?.rawValue ?? 0))
        mix(UInt64(cellIdentity))
        // Only when set, so a cell without a location keeps its track order.
        if let locationMusicType {
            mix(UInt64(locationMusicType.rawValue))
        }
        for region in regions {
            mix(UInt64(region.rawValue))
        }
        return hash
    }

    public init(
        isInterior: Bool,
        cellMusicType: FormID?,
        locationMusicType: FormID? = nil,
        regions: [FormID],
        worldspaceMusicType: FormID?,
        cellIdentity: UInt32
    ) {
        self.isInterior = isInterior
        self.cellMusicType = cellMusicType
        self.locationMusicType = locationMusicType
        self.regions = regions
        self.worldspaceMusicType = worldspaceMusicType
        self.cellIdentity = cellIdentity
    }
}

/// The three music states milestone 9.2.3 names. Derivation and limits:
/// docs/skyrim/audio/music.md.
nonisolated public enum MusicState: String, Equatable, Sendable, CaseIterable {
    /// Any interior CELL, whatever playlist it selects.
    case interior
    /// Exterior whose selected MUSC editor id follows Bethesda's town naming
    /// convention (`MUSTown...`).
    case town
    /// Every other exterior, including one with no playlist at all.
    case exploration
    /// The player is in combat. Not derived from the streamer context:
    /// `WorldMusicDirector.setCombatActive(_:)` selects a MUSC directly, so leaving
    /// combat restores the interrupted selection.
    case combat
    /// One selection for a moment, such as a level up or a cleared dungeon, named by
    /// the default objects. When its track ends, the interrupted music comes back.
    case special

    public var displayName: String {
        switch self {
        case .interior: "interior"
        case .town: "town"
        case .exploration: "exploration"
        case .combat: "combat"
        case .special: "special"
        }
    }
}

/// How the director walks the playlist once a track ends.
nonisolated public enum MusicPlaylistAdvance: String, Equatable, Sendable {
    /// MUSC "Plays One Selection": one track, then silence.
    case stopAfterOne
    /// No cycle flag: the single chosen track repeats for as long as the
    /// selection stays current.
    case repeatCurrent
    /// MUSC "Cycle Tracks": advance to the next track at end of file, wrapping
    /// at the end of the list.
    case cycle
}

/// A palette's layers and timing, built from its `SNAM`.
nonisolated public struct MusicPalette: Equatable, Sendable {
    public static let maximumLayers = 3

    /// Each layer's children; an empty layer stays silent.
    public let layers: [[PlayableMusicTrack]]
    public let durationSeconds: Float
    /// `DNAM`, cut down to `FLTV`.
    public let fadeOutSeconds: Float

    public init(layers: [[PlayableMusicTrack]], duration: Float?, fadeOut: Float?) {
        self.layers = Array(layers.prefix(Self.maximumLayers))
        let duration = duration.map { $0.isFinite ? max($0, 0) : 0 } ?? 0
        durationSeconds = duration
        fadeOutSeconds = min(max(fadeOut ?? 0, 0), duration)
    }

    /// Splits `SNAM` at each null entry into at most three layers.
    public static func layers<Child>(_ entries: [Child?]) -> [[Child]] {
        var layers: [[Child]] = [[]]
        for entry in entries {
            if let entry {
                layers[layers.count - 1].append(entry)
            } else if layers.count < maximumLayers {
                layers.append([])
            } else {
                break
            }
        }
        return layers
    }
}

/// One MUST track reduced to what playback needs.
nonisolated public struct PlayableMusicTrack: Equatable, Sendable {
    let editorID: String?
    /// Canonical VFS key of the ANAM stream. Nil on a silent track and a palette.
    public let path: String?
    /// A silent track's `FLTV`: seconds of silence before the next track.
    public var silenceSeconds: Float?
    /// `BNAM`, the finale a cue point stop plays.
    public var finalePath: String?
    /// `FNAM`, seconds.
    public var cuePoints: [Float] = []
    /// `LNAM`.
    public var loop: MusicLoop?
    /// A palette plays its layers instead of a file.
    public var palette: MusicPalette?

    public init(
        editorID: String?,
        path: String?,
        silenceSeconds: Float? = nil,
        palette: MusicPalette? = nil
    ) {
        self.editorID = editorID
        self.path = path
        self.silenceSeconds = silenceSeconds
        self.palette = palette
    }
}

/// A resolved playlist: which MUSC won the precedence chain, the tracks it
/// contributes in play order, and the transition policy. Equatable so the
/// director can skip a restart when a new context resolves to the same music.
nonisolated public struct MusicSelection: Equatable, Sendable {
    /// Depth bound on nested palettes, OpenSky's own guard.
    static let maximumPaletteDepth = 4

    public let state: MusicState
    /// The MUSC that won; nil when nothing was selectable.
    public let musicType: FormID?
    public let editorID: String?
    /// Play order for a cycling type; the other types pick from it at random.
    public let tracks: [PlayableMusicTrack]
    public let advance: MusicPlaylistAdvance
    /// Seconds this type's track fades over when another type stops it.
    public let crossfadeSeconds: Float
    /// The low byte of `PNAM`; 100 without one.
    public var priority = MusicPlayRules.noMusicPriority
    /// "Ducks Current Track": the playing track is lowered, not stopped.
    public var ducksCurrentTrack = false
    /// The lowered track's gain while this type plays.
    public var duckedGain: Float = 1
    public var doesNotQueue = false

    public var isSilent: Bool {
        tracks.isEmpty
    }

    /// Label for the readout: editor id when the record has one, else the
    /// FormID, else "none".
    public var displayName: String {
        if let editorID, !editorID.isEmpty {
            return editorID
        }
        return musicType?.description ?? "none"
    }

    public static func silent(state: MusicState) -> MusicSelection {
        MusicSelection(
            state: state,
            musicType: nil,
            editorID: nil,
            tracks: [],
            advance: .stopAfterOne,
            crossfadeSeconds: MusicPlayRules.minimumStopFadeSeconds
        )
    }

    /// This selection relabelled with another state, which is how a MUSC
    /// resolved through the ordinary chain becomes the combat selection: the
    /// tracks, the advance policy and the crossfade are the record's, and only
    /// the state — a game-system fact, not a record one — is imposed.
    public func labelled(_ state: MusicState) -> MusicSelection {
        var labelled = MusicSelection(
            state: state,
            musicType: musicType,
            editorID: editorID,
            tracks: tracks,
            advance: advance,
            crossfadeSeconds: crossfadeSeconds
        )
        labelled.priority = priority
        labelled.ducksCurrentTrack = ducksCurrentTrack
        labelled.duckedGain = duckedGain
        labelled.doesNotQueue = doesNotQueue
        return labelled
    }

    /// Walks the precedence chain for `context` and resolves the winner. An
    /// absent store, an unresolvable link, or a playlist with no playable file
    /// all degrade to a silent selection rather than throwing.
    public static func resolve(
        context: MusicContext,
        musicStore: MusicRecordStore?,
        weatherStore: WeatherStore?
    ) -> MusicSelection {
        let fallbackState: MusicState = context.isInterior ? .interior : .exploration
        guard
            let musicStore,
            let selected = selectMusicType(
                context: context, musicStore: musicStore, weatherStore: weatherStore
            )
        else {
            return .silent(state: fallbackState)
        }
        return resolve(
            musicType: selected,
            musicStore: musicStore,
            isInterior: context.isInterior,
            seed: context.seed
        )
    }

    /// Resolves one named MUSC directly. The readout's force control uses this;
    /// the context path funnels into it after picking a winner.
    public static func resolve(
        musicType id: FormID,
        musicStore: MusicRecordStore,
        isInterior: Bool = false,
        seed: UInt64 = 0
    ) -> MusicSelection {
        guard let resolved = attempt({ try musicStore.resolve(musicType: id) }) else {
            return .silent(state: isInterior ? .interior : .exploration)
        }
        let type = resolved.musicType
        let state = derivedState(isInterior: isInterior, editorID: type.editorID)
        let playable = resolved.tracks.compactMap {
            playable($0, musicStore: musicStore, depth: 0)
        }
        let ordered = type.flags.contains(.maintainTrackOrder)
            ? playable
            : deterministicOrder(playable, seed: seed)
        let advance = advancePolicy(flags: type.flags)
        var selection = MusicSelection(
            state: state,
            musicType: type.formID,
            editorID: type.editorID,
            tracks: ordered,
            advance: advance,
            crossfadeSeconds: MusicPlayRules.stopFadeSeconds(fadeDuration: type.fadeDuration)
        )
        selection.priority = MusicPlayRules.priority(type.priority)
        selection.ducksCurrentTrack = type.flags.contains(.ducksCurrentTrack)
        selection.duckedGain = MusicPlayRules.duckedGain(ducking: (type.duckingDecibels ?? 0) * 100)
        selection.doesNotQueue = type.flags.contains(.doesNotQueue)
        return selection
    }

    // MARK: - Precedence

    /// CELL.XCMO, then LCTN.NAM1, then the first REGN.RDMO among the cell's
    /// regions (record order), then WRLD.ZNAM. A link that names a MUSC the store does not
    /// hold is skipped so a broken override cannot silence the world.
    private static func selectMusicType(
        context: MusicContext,
        musicStore: MusicRecordStore,
        weatherStore: WeatherStore?
    ) -> FormID? {
        for link in [context.cellMusicType, context.locationMusicType] {
            if let link, musicStore.musicType(link) != nil {
                return link
            }
        }
        for regionID in context.regions {
            guard
                let music = weatherStore?.region(regionID)?.musicType,
                musicStore.musicType(music) != nil
            else { continue }
            return music
        }
        if let world = context.worldspaceMusicType, musicStore.musicType(world) != nil {
            return world
        }
        return nil
    }

    // MARK: - State inference

    /// Bethesda's exterior town playlists are all named `MUSTown<City>`; the
    /// exploration ones are `MUSExplore...`. There is no authored "town" bit
    /// anywhere in the records, so the editor id is the only signal available.
    private static let townEditorIDPrefix = "mustown"

    /// Bethesda's combat playlists are named `MUSCombat<Something>`. That is a
    /// naming convention, not data: a load order that renames them selects nothing
    /// and the music stays as it was (docs/skyrim/audio/music.md).
    public static let combatEditorIDPrefix = "muscombat"

    private static func derivedState(isInterior: Bool, editorID: String?) -> MusicState {
        if isInterior {
            return .interior
        }
        guard let editorID, editorID.lowercased().hasPrefix(townEditorIDPrefix) else {
            return .exploration
        }
        return .town
    }

    // MARK: - Playlist assembly

    private static func advancePolicy(flags: MusicType.Flags) -> MusicPlaylistAdvance {
        if flags.contains(.playsOneSelection) {
            return .stopAfterOne
        }
        return flags.contains(.cycleTracks) ? .cycle : .repeatCurrent
    }

    /// A silent track becomes its `FLTV` seconds of silence, and is dropped without a
    /// positive duration. A palette keeps its layers. A single track keeps its file,
    /// finale, cue points, and loop, and is dropped when the file name fails the
    /// `music\` path rules.
    private static func playable(
        _ track: MusicTrack, musicStore: MusicRecordStore, depth: Int
    ) -> PlayableMusicTrack? {
        switch track.trackType {
        case .silentTrack:
            guard let seconds = track.duration, seconds.isFinite, seconds > 0 else {
                return nil
            }
            return PlayableMusicTrack(editorID: track.editorID, path: nil, silenceSeconds: seconds)
        case .palette:
            guard depth < maximumPaletteDepth else { return nil }
            let children = track.tracks.map { id -> [PlayableMusicTrack]? in
                guard id.nonNull != nil else { return nil }
                guard
                    let child = musicStore.musicTrack(id),
                    let played = playable(child, musicStore: musicStore, depth: depth + 1)
                else { return [] }
                // A nested palette's children join this layer (OpenSky's choice).
                return played.palette?.layers.flatMap(\.self) ?? [played]
            }
            let layers = MusicPalette.layers(children).map { $0.flatMap(\.self) }
            let palette = MusicPalette(
                layers: layers, duration: track.duration, fadeOut: track.fadeOut
            )
            return PlayableMusicTrack(editorID: track.editorID, path: nil, palette: palette)
        case .singleTrack, .unknown, nil:
            guard let path = track.trackFileName.flatMap(MusicRecordStore.canonicalMusicPath)
            else { return nil }
            var playable = PlayableMusicTrack(editorID: track.editorID, path: path)
            playable.finalePath = track.finaleFileName.flatMap(MusicRecordStore.canonicalMusicPath)
            playable.cuePoints = track.cuePoints
            playable.loop = track.loopData.flatMap {
                MusicLoop(begin: $0.beginSeconds, end: $0.endSeconds, count: $0.count)
            }
            return playable
        }
    }

    /// Fisher-Yates over a seeded generator. Hand-rolled rather than
    /// `shuffled(using:)` so the ordering is pinned by this repository, not by
    /// whatever the standard library's algorithm happens to be.
    public static func deterministicOrder(
        _ tracks: [PlayableMusicTrack],
        seed: UInt64
    ) -> [PlayableMusicTrack] {
        guard tracks.count > 1 else { return tracks }
        var generator = SplitMix64(seed: seed)
        var out = tracks
        for index in stride(from: out.count - 1, to: 0, by: -1) {
            let pick = Int(generator.next(upperBound: UInt64(index + 1)))
            out.swapAt(index, pick)
        }
        return out
    }
}
