// The audio engine, the three world directors, and the audio picker
// state. Rules live in `AudioLabCore`; the app answers `AudioWorld`
// (docs/opensky/core/coordinators.md).

import Foundation
public import OpenSkyActorPresentation
public import OpenSkyAudio
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyPhysics
public import OpenSkyPlayer
import OpenSkyWeather
public import OpenSkyWorldInterface
import simd

/// What the audio coordinator reads from the running session.
public protocol AudioWorld: AnyObject {
    /// The stores the directors resolve against; nil without game data.
    var audioWorldData: (any AudioRecordsPort)? { get }
    var audioFileSystem: (any GameFileSource)? { get }
    var audioListenerPose: (position: SIMD3<Float>, yaw: Float) { get }
    /// Nil before the player body is assembled.
    var playerFootstepArmatures: [FormID]? { get }
    /// Both nil without a renderer.
    var playerGait: LocomotionGait? { get }
    var playerFeetPosition: SIMD3<Float>? { get }
    var audioAnimationTime: Float { get }
    /// The lip-sync driver of the actor the dialogue menu faces.
    func lipSyncTarget() -> LipSyncPlayback?
    /// Whether a run of conditions passes with the player as subject.
    func playerConditionsPass(_ conditions: [Condition]) -> Bool
    /// The engine started. The renderer's audio tick drives the listener, the playlist,
    /// region sounds, and footsteps from here on.
    func audioStarted(
        engine: WorldAudioEngine,
        sounds: WorldAudioSoundDirector,
        music: WorldMusicDirector,
        footsteps: WorldAudioFootstepDirector
    )
    /// The lip-sync driver of one actor, or nil when it has no TRI bindings loaded.
    func lipSyncTarget(for speaker: ReferenceKey) -> LipSyncPlayback?
    /// The behaviour graph variables the lips of `speaker`'s race set, in slot order.
    func lipVariableNames(of speaker: ReferenceKey) -> [String]
    /// Sets number variables of `speaker`'s behaviour graph by name.
    func setLipVariables(_ values: [String: Float], of speaker: ReferenceKey)
    /// Where `speaker`'s voice comes from, in native units; nil when it is not loaded.
    func speakerHeadPosition(of speaker: ReferenceKey) -> SIMD3<Float>?
    /// The reference origin of `speaker`, at its feet; nil when it is not loaded.
    func speakerFeetPosition(of speaker: ReferenceKey) -> SIMD3<Float>?
    /// Whether `speaker` is the player or a loaded actor.
    func isActorSpeaker(_ speaker: ReferenceKey) -> Bool
    /// Whether `speaker` is the actor the player is in conversation with.
    func isConversationSpeaker(_ speaker: ReferenceKey) -> Bool
}

extension AudioWorld {
    public func isConversationSpeaker(_: ReferenceKey) -> Bool {
        false
    }
}

public final class AudioCoordinator {
    public private(set) var engine: WorldAudioEngine?
    public private(set) var soundDirector: WorldAudioSoundDirector?
    public private(set) var musicDirector: WorldMusicDirector?
    public private(set) var footstepDirector: WorldAudioFootstepDirector?
    /// Effect, footstep, and ambience files, shared by the directors. Nil before audio is on.
    public private(set) var assets: AudioAssetLoader?
    /// Voice line bytes for the lab trigger, read off the main actor.
    var voiceFiles: AssetLoader<String, Data>?
    weak let world: (any AudioWorld)?
    /// Enumerating every archive entry is not free, so the list builds off the main actor.
    var musicFileNames: [String]?
    /// Set once the list is requested; a test awaits it.
    var musicListing: Task<Void, Never>?
    var voice = VoiceLabState()
    var speech = SpeechState()

    public init(world: any AudioWorld) {
        self.world = world
    }

    /// Runs once, when the first enable builds the engine.
    public let engineStarted = FrameSchedule<AudioEngineStartStep, Void>()

    /// The first enable builds the engine and the directors once.
    public var audioEnabled: Bool {
        get { engine?.isEnabled ?? false }
        set {
            if newValue, engine == nil {
                buildEngine()
                engineStarted(())
            }
            engine?.isEnabled = newValue
        }
    }

    public func updateFootstepSets(armatures: [FormID]) {
        footstepDirector?.updateFootstepSets(armatures: armatures)
    }

    /// Empty until the list is built; the readout refreshes and then shows it.
    var selectableAudioFileNames: [String] {
        if let musicFileNames {
            return musicFileNames
        }
        if musicListing == nil, let files = world?.audioFileSystem {
            musicListing = Task { [weak self] in
                let names = await Self.listPaths(files: files, AudioLabCore.musicPaths(in:))
                self?.musicFileNames = names
            }
        }
        return []
    }

    @concurrent
    nonisolated static func listPaths(
        files: any GameFileSource,
        _ select: @Sendable ([VFSEntry]) -> [String]
    ) async -> [String] {
        select(files.archiveEntries())
    }

    /// Nil when the play started or waits for its file; else the reason.
    func playAudioFile(named name: String) -> AudioTriggerRefusal? {
        EngineBuild(owner: self).playAudioFile(named: name)
    }

    /// Holds across the engine's lazy start, so a run muted early stays silent.
    public var outputMuted = false {
        didSet { engine?.isOutputMuted = outputMuted }
    }

    /// The frame's drain point: loaded sound files start the plays that waited.
    public func drainLoads() {
        assets?.drain()
        musicDirector?.drainLoads()
        drainVoice()
    }

    func triggerPosition() -> SIMD3<Float> {
        let pose = world?.audioListenerPose ?? (.zero, 0)
        return AudioLabCore.triggerPosition(camera: pose.position, yaw: pose.yaw)
    }

    private func buildEngine() {
        EngineBuild(owner: self).build()
    }
}

extension AudioCoordinator {
    /// Region sounds follow the current weather and their `SNDR` conditions, and music
    /// follows its `MUST` conditions.
    enum RegionSoundGate {
        static func gate(_ music: WorldMusicDirector, world: (any AudioWorld)?) {
            music.conditionsPass = { [weak world] conditions in
                world?.playerConditionsPass(conditions) ?? true
            }
        }

        static func gate(_ director: WorldAudioSoundDirector, world: (any AudioWorld)?) {
            let weather = world?.audioWorldData?.weatherSystem
            director.regionGates.currentWeather = { [weak weather] in
                guard let weather, let id = weather.currentWeatherID else { return .none }
                return weather.store.weather(id)?.data?.precipitation ?? .none
            }
            director.regionGates.soundConditionsPass = { [weak world] conditions in
                world?.playerConditionsPass(conditions) ?? true
            }
        }
    }
}

extension PlayerBody {
    /// Every armature of the third-person body, skin included
    /// (docs/skyrim/audio/footstep-sounds.md#which-sound).
    public var footstepArmatures: [FormID] {
        assembly.visual.parts.map(\.armature)
    }
}

extension AudioCoordinator {
    /// Builds the engine and its directors on first use, and plays a test file on it.
    struct EngineBuild {
        unowned let owner: AudioCoordinator

        func build() {
            let engine = WorldAudioEngine()
            engine.isOutputMuted = owner.outputMuted
            owner.engine = engine
            let world = owner.world
            let audioData = world?.audioWorldData
            let weatherStore = audioData?.weatherSystem?.store
            let fileSystem = world?.audioFileSystem
            let assets = fileSystem.map { AudioAssetLoader(files: $0) }
                ?? AudioAssetLoader(immediate: { throw VFSError.fileNotFound(path: $0) })
            owner.assets = assets
            owner.voiceFiles = fileSystem.map { files in
                AssetLoader { path in
                    try VoiceLineFiles.contents(
                        forPath: path, exists: files.exists, read: files.contents(forPath:)
                    )
                }
            }
            let director = WorldAudioSoundDirector(
                engine: engine,
                soundStore: audioData?.soundStore,
                weatherStore: weatherStore,
                aspcStore: audioData?.aspcStore,
                assets: assets,
                effectRecords: audioData?.effectRecords
            )
            RegionSoundGate.gate(director, world: owner.world)
            owner.soundDirector = director
            let music = WorldMusicDirector(
                engine: engine,
                musicStore: audioData?.musicStore,
                weatherStore: weatherStore,
                fileSystem: fileSystem
            )
            RegionSoundGate.gate(music, world: owner.world)
            owner.musicDirector = music
            let footsteps = WorldAudioFootstepDirector(
                engine: engine,
                footstepStore: audioData?.footstepStore,
                soundStore: audioData?.soundStore,
                assets: assets
            )
            footsteps.materialTypes = audioData?.materialTypes ?? .empty
            footsteps.outputModels = director.outputModels
            owner.footstepDirector = footsteps
            world?.audioStarted(
                engine: engine,
                sounds: director,
                music: music,
                footsteps: footsteps
            )
            // The body is usually assembled before audio is on, so do not wait for an equip change.
            if let armatures = world?.playerFootstepArmatures {
                footsteps.updateFootstepSets(armatures: armatures)
            }
        }

        func playAudioFile(named name: String) -> AudioTriggerRefusal? {
            guard let engine = owner.engine, engine.isRunning, let assets = owner.assets else {
                return .engineNotRunning
            }
            var reason: AudioTriggerRefusal?
            let position = owner.triggerPosition()
            assets.request(name) { result in
                do {
                    // Vanilla `.xwm` is all music, but the trigger tests the positional path.
                    try engine.playPositional(asset: result.get(), request: AudioPlayRequest(
                        name: name, category: .effects, worldPosition: position
                    ))
                } catch {
                    reason = .playFailed(reason: String(describing: error))
                }
            }
            return reason
        }
    }
}
