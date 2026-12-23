// Music director: subscribes to the streamer's music context, keeps the game's priority
// list of music types over it, and owns the non-positional sources that play them.
// Separate from `WorldAudioSoundDirector`, because music sources have their own
// lifetime rules. Failures degrade to silence with a reason.
// See docs/skyrim/audio/music.md.

public import Foundation
public import OpenSkyAudio
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface

@MainActor
public final class WorldMusicDirector {
    static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "WorldMusicDirector"
    )

    let engine: WorldAudioEngine
    let musicStore: MusicRecordStore?
    private let weatherStore: WeatherStore?
    /// Tracks load off the main actor in production; tests load on the caller.
    let trackSource: TrackSource
    /// Pauses nest: the music comes back when the last one ends.
    var pauses = 0
    static let pauseFadeSeconds: Float = 0.5

    /// Music playback. Toggling takes effect immediately: off stops every music
    /// source, on starts the type on top of the list again.
    public var musicEnabled = true {
        didSet {
            guard musicEnabled != oldValue else { return }
            restartTop()
        }
    }

    /// The type on top of the list, whether or not it sounds.
    private(set) var desiredSelection = MusicSelection.silent(state: .exploration)
    /// The types over the cell's music, in the order they joined: scripts, combat, and
    /// special moments. The best priority plays; on a tie the one on top stays.
    var listEntries: [MusicListEntry] = []
    /// The music types scripts added with `MusicType.Add`, oldest first.
    public var scriptedMusic: [FormID] {
        listEntries.compactMap { if case let .scripted(id) = $0.kind { id } else { nil } }
    }

    /// What the cell's music chain chose; it plays when the list is empty.
    var contextSelection = MusicSelection.silent(state: .exploration)
    /// What sounds for `desiredSelection`.
    var playing: PlayingMusic?
    /// Types lowered by a ducking type, newest last. Each fades back up when on top again.
    var ducked: [PlayingMusic] = []
    /// Tracks that still finish their stop: a cue point and finale, or a palette's clock.
    var outgoing: [OutgoingMusic] = []
    /// Sources fading out on their way to retirement.
    var retiringSourceIDs: [Int] = []
    /// Finales whose files still load.
    var pendingFinales: [PlayableMusicTrack] = []
    /// Waits for `outgoing` to finish before the top type starts.
    var startWaits = false
    var generator = SplitMix64(seed: 0x5E_ED0F_0005)
    /// What each `MUSC` remembers of its picks.
    var pickMemories: [FormID: MusicPickMemory] = [:]
    /// The children each palette's layers played last, by `MUST`.
    var lastPaletteChildren: [FormID: [Int?]] = [:]
    /// Files that did not load; their tracks are never picked again.
    var failedPaths: Set<String> = []
    /// Whether a track's conditions pass, with the player as subject.
    public var conditionsPass: ([Condition]) -> Bool = { _ in true }

    /// Most recent failure; nil when the last start succeeded.
    public internal(set) var lastMusicRefusal: MusicRefusal?

    public var lastMusicError: String? {
        lastMusicRefusal?.text
    }

    /// Seconds the current track has been sounding, advanced from the frame delta.
    public var currentTrackElapsedSeconds: Float {
        playing?.elapsedSeconds ?? 0
    }

    var trackIndex: Int {
        playing?.trackIndex ?? 0
    }

    init(
        engine: WorldAudioEngine,
        musicStore: MusicRecordStore?,
        weatherStore: WeatherStore?,
        fileSystem: (any GameFileSource)?
    ) {
        self.engine = engine
        self.musicStore = musicStore
        self.weatherStore = weatherStore
        guard let fileSystem else {
            trackSource = .immediate { _ in throw NSError(domain: "WorldMusicDirector", code: 1) }
            return
        }
        trackSource = .loader(AssetLoader { path in
            let file = try MusicRecordStore.loadAudioFile(at: path) {
                try fileSystem.contents(forPath: $0)
            }
            return try MusicTrackAsset(name: file.key, asset: AudioFileAsset(data: file.data))
        })
    }

    /// Test seam: same shape as the production init but takes a file loader
    /// closure directly so tests need no VirtualFileSystem.
    public init(
        engine: WorldAudioEngine,
        musicStore: MusicRecordStore?,
        weatherStore: WeatherStore?,
        fileLoader: @escaping (String) throws -> Data
    ) {
        self.engine = engine
        self.musicStore = musicStore
        self.weatherStore = weatherStore
        trackSource = .immediate(fileLoader)
    }

    /// Takes loaded tracks in. The frame calls it at its asset drain point.
    public func drainLoads() {
        if case let .loader(loader) = trackSource {
            loader.drain()
        }
    }

    // MARK: - Streamer event hook

    /// `CellStreamer.onMusicContextChanged` subscriber. A context that resolves to the
    /// same selection is a no-op, so the track keeps playing across a cell boundary.
    public func handleMusicContext(_ context: MusicContext) {
        generator = SplitMix64(seed: generator.next() ^ context.seed)
        contextSelection = MusicSelection.resolve(
            context: context, musicStore: musicStore, weatherStore: weatherStore
        )
        refreshTop()
    }

    /// Per-frame drive. `deltaTime` is the renderer's paused-aware delta.
    public func tick(deltaTime: Float) {
        pruneRetiringSources()
        for index in ducked.indices {
            ducked[index].voice.passTime(deltaTime)
        }
        startFinales()
        tickOutgoing(deltaTime: deltaTime)
        if startWaits {
            guard outgoing.isEmpty else { return }
            startWaits = false
            startDesired()
            return
        }
        tickPlaying(deltaTime: deltaTime)
    }

    /// The game's music plays on in menus, so a paused world still fades, ends, and
    /// starts this director's own tracks; every other sound stays frozen.
    public func tickWhilePaused(deltaTime: Float) {
        engine.advanceFades(deltaTime: deltaTime, only: ownedSourceIDs)
        engine.retireFinishedSources(only: ownedSourceIDs)
        tick(deltaTime: deltaTime)
    }

    // MARK: - Readout entry points

    /// MUSC editor ids the readout can offer, sorted. Empty without music data.
    public var selectableMusicTypeNames: [String] {
        guard let musicStore else { return [] }
        return musicStore.musicTypes.values
            .compactMap(\.editorID)
            .filter { !$0.isEmpty }
            .sorted()
    }

    /// Forces the named MUSC to play as the cell's music, bypassing the precedence chain.
    @discardableResult
    public func forcePlayMusicType(named name: String) -> MusicRefusal? {
        guard let musicStore else {
            lastMusicRefusal = .noMusicData
            return lastMusicRefusal
        }
        guard
            let match = musicStore.musicTypes.values.first(where: { $0.editorID == name })
        else {
            lastMusicRefusal = .unknownMusicType(name)
            return lastMusicRefusal
        }
        return forcePlayMusicType(formID: match.formID)
    }

    @discardableResult
    public func forcePlayMusicType(formID: FormID) -> MusicRefusal? {
        guard let musicStore else {
            lastMusicRefusal = .noMusicData
            return lastMusicRefusal
        }
        let selection = MusicSelection.resolve(musicType: formID, musicStore: musicStore)
        guard !selection.isSilent else {
            lastMusicRefusal = .noPlayableTrack(formID)
            return lastMusicRefusal
        }
        contextSelection = selection
        if listEntries.isEmpty {
            switchTo(selection, force: true)
        }
        return lastMusicRefusal
    }

    /// Force-stops music by adopting the empty context. The next cell change
    /// resolves a fresh selection and starts it again.
    public func stopMusic() {
        handleMusicContext(.empty)
    }

    /// What the readout shows, derived from live engine sources.
    public var currentMusicDescription: String {
        guard let name = currentTrackName else { return "none" }
        return "\(desiredSelection.displayName) — \(name)"
    }

    /// VFS path of the track currently sounding, or nil when silent.
    public var currentTrackName: String? {
        guard let id = playing?.sourceIDs.first else { return nil }
        return engine.sources.first { $0.id == id }?.name
    }

    /// Name of the derived state (`exploration`, `town`, `interior`).
    public var currentStateName: String {
        desiredSelection.state.displayName
    }

    // MARK: - The list

    /// The selection that should sound: the best list entry, or the cell's music.
    func topSelection() -> MusicSelection {
        var best: MusicListEntry?
        for entry in listEntries
            where best.map({ entry.selection.priority < $0.selection.priority }) ?? true
        {
            best = entry
        }
        // On a tie the entry already on top stays.
        if
            let best, let current = listEntries.first(where: { $0.selection == desiredSelection }),
            current.selection.priority <= best.selection.priority
        {
            return current.selection
        }
        return best?.selection ?? contextSelection
    }

    /// The priority a "Does Not Queue" type must beat.
    var topPriority: Int {
        listEntries.isEmpty ? MusicPlayRules.noMusicPriority : topSelection().priority
    }

    func refreshTop(force: Bool = false) {
        switchTo(topSelection(), force: force)
    }

    /// Moves the music to `selection`: a ducking type lowers the playing track, a
    /// ducked type fades back up, and any other change stops the playing type first.
    func switchTo(_ selection: MusicSelection, force: Bool = false) {
        guard force || selection != desiredSelection else { return }
        let outgoingFade = desiredSelection.crossfadeSeconds
        desiredSelection = selection
        guard pauses == 0, musicEnabled, engine.isRunning else {
            stopEverything(overSeconds: pauses > 0 ? Self.pauseFadeSeconds : 0)
            return
        }
        if selection.ducksCurrentTrack, var current = playing, !selection.isSilent {
            for id in current.duckableSourceIDs {
                engine.fadeSource(
                    id: id, to: selection.duckedGain, overSeconds: MusicPlayRules.duckFadeSeconds,
                    curve: .decibels
                )
            }
            current.tracking = false
            ducked.append(current)
            playing = nil
            startDesired()
            return
        }
        if let current = playing {
            stop(current, overSeconds: outgoingFade)
            playing = nil
        }
        // Lowered types that are no longer wanted stop with the rest.
        ducked.removeAll { entry in
            guard entry.selection != selection, !listContains(entry.selection) else { return false }
            stop(entry, overSeconds: entry.selection.crossfadeSeconds)
            return true
        }
        if outgoing.isEmpty {
            startDesired()
        } else {
            startWaits = true
        }
    }

    /// Starts or fades back up the top type.
    func startDesired() {
        guard let index = ducked.lastIndex(where: { $0.selection == desiredSelection }) else {
            playNext(starting: true)
            return
        }
        // A track that ended while it was ducked is found by the next tick, which picks again.
        var resumed = ducked.remove(at: index)
        for id in resumed.duckableSourceIDs {
            engine.fadeSource(
                id: id, to: 1, overSeconds: MusicPlayRules.unduckFadeSeconds, curve: .decibels
            )
        }
        resumed.tracking = true
        playing = resumed
    }

    private func listContains(_ selection: MusicSelection) -> Bool {
        listEntries.contains { $0.selection == selection } || contextSelection == selection
    }

    /// Stops every music source and starts the top type again.
    func restartTop() {
        stopEverything(overSeconds: 0)
        refreshTop(force: true)
    }

    func stopEverything(overSeconds seconds: Float) {
        for id in ownedSourceIDs {
            retire(id, overSeconds: seconds)
        }
        ducked = []
        outgoing = []
        pendingFinales = []
        playing = nil
        startWaits = false
    }
}

/// One type over the cell's music.
struct MusicListEntry {
    enum Kind: Equatable {
        case scripted(FormID)
        case combat
        case special
    }

    let kind: Kind
    let selection: MusicSelection
}

nonisolated struct MusicTrackAsset: Sendable {
    let name: String
    let asset: AudioFileAsset
}

enum TrackSource {
    case loader(AssetLoader<String, MusicTrackAsset>)
    case immediate((String) throws -> Data)
}
