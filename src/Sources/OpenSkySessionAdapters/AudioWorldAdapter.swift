// App side of `AudioCoordinator`: answers `AudioWorld` from the renderer and
// the streamer. The rules live in the coordinator (docs/opensky/core/coordinators.md).

import OpenSkyActorPresentation
public import OpenSkyAudio
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyEffects
import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyLoading
import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkyRuntimeState
public import OpenSkySessionInterface
public import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `AudioWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol AudioWorldHost: AnyObject, SendableMetatype {
    var audio: any AudioPort { get }
    var audioFileSystem: (any GameFileSource)? { get }
    var combat: any CombatPort { get }
    var soundMixTimings: SoundMixTimings { get }
    var controllerRumble: any ControllerRumblePort { get }
    var effects: any EffectsPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var runtimeStateWorld: any RuntimeStateWorldPort { get }
    var sessionRecords: (any SessionRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
    /// Hands the started engine and directors to the session, which owns them.
    func takeStartedAudio(_ audio: StartedAudio)
}

/// The engine and directors the audio coordinator started, in one value, so a host
/// that takes them needs no import of the world module.
public struct StartedAudio {
    public let engine: WorldAudioEngine
    public let sounds: WorldAudioSoundDirector
    public let music: WorldMusicDirector
    public let footsteps: WorldAudioFootstepDirector
}

/// Answers `AudioWorld` from the session systems `game` owns.
/// Every host an `AudioWorldAdapter` part reads, all one object.
public typealias AudioWorldHosts = AudioListenerHost & AudioMixHost & AudioWorldHost

public final class AudioWorldAdapter {
    public let game: any AudioWorldHost

    let hosts: any AudioWorldHosts
    /// The lights of each attached cell that name a sound.
    let placedLights = PlacedLightSounds()

    public var listener: AudioListenerAdapter {
        AudioListenerAdapter(game: hosts)
    }

    public var mix: AudioMixAdapter {
        AudioMixAdapter(game: hosts)
    }

    public init(game: some AudioWorldHosts) {
        hosts = game
        self.game = game
    }
}

extension AudioWorldAdapter {
    /// Gives the engine the loaded sound categories; without them it keeps its own mix.
    /// The footstep records, which name the decal each impact leaves.
    public var footstepStore: FootstepStore? {
        game.sessionRecords?.footstepStore
    }

    public func applySoundMix(to engine: WorldAudioEngine) {
        guard let store = game.sessionRecords?.soundStore else { return }
        engine.soundMix = SoundCategoryMix(
            categories: store.categories, roles: store.categoryRoles,
            timings: game.soundMixTimings
        )
    }
}

extension AudioWorldAdapter: AudioWorld {
    public var audioWorldData: (any AudioRecordsPort)? {
        game.sessionRecords
    }

    public var audioFileSystem: (any GameFileSource)? {
        game.audioFileSystem
    }

    public func audioStarted(
        engine: WorldAudioEngine,
        sounds: WorldAudioSoundDirector,
        music: WorldMusicDirector,
        footsteps: WorldAudioFootstepDirector
    ) {
        game.takeStartedAudio(
            StartedAudio(engine: engine, sounds: sounds, music: music, footsteps: footsteps)
        )
        applySoundMix(to: engine)
        EngineStart.wire(self)
        footsteps.onImpact = EngineStart.impacts(self)
    }
}

extension AudioWorldAdapter {
    /// Wires the audio once its engine has started.
    enum EngineStart {}
}

extension AudioWorldAdapter.EngineStart {
    /// The rumble and mix reads the session asks for once audio runs.
    static func wire(_ owner: AudioWorldAdapter) {
        owner.game.gameSession?.soundRumble = { [weak owner] levels in
            guard let owner else { return }
            let melee = owner.game.combat.melee
            let power = melee.map {
                $0.state.attackPhase.isAttacking && $0.strikeKind.isPowerAttack
            } ?? false
            let sound = levels.motors(powerAttack: power)
            let session = owner.game.gameSession
            let shake = session?.audio.controllerShakeMotors ?? .silent
            owner.game.controllerRumble.follow(SoundRumble(
                small: max(sound.small, shake.small), big: max(sound.big, shake.big)
            ))
        }
        owner.game.gameSession?
            .soundMixInputs = { [weak owner] in owner?.mix.soundMixInputs() ?? SoundMixInputs() }
    }

    /// Each footstep impact shows its effect and decal on the ground.
    static func impacts(_ owner: AudioWorldAdapter) -> (Impact, SIMD3<Float>) -> Void {
        let store = owner.footstepStore
        return { [weak game = owner.game] impact, position in
            game?.effects.showImpact(
                impact, decal: store?.decal(of: impact), at: position, on: .ground
            )
        }
    }
}
