public import OpenSkyAudio
import OpenSkyBehavior
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// The world audio graph, the directors, and the sound mix inputs. Part of `GameSessionPort`.
public protocol SessionAudioPort: AnyObject {
    associatedtype WorldAudioSoundDirector: WorldAudioSoundDirectorPort
    associatedtype WorldAudioFootstepDirector: WorldAudioFootstepDirectorPort
    associatedtype AnimationEventCoordinator: AnimationEventPort
    var animationEvents: AnimationEventCoordinator? { get }
    var footstepDirector: WorldAudioFootstepDirector? { get set }
    var lastAudioUpdateMS: Double { get set }
    var soundDirector: WorldAudioSoundDirector? { get set }
    var soundMixInputs: (() -> SoundMixInputs)? { get set }
    var soundRumble: ((SoundRumble) -> Void)? { get set }
    /// The script controller shakes still running.
    var controllerShake: ControllerShakeQueue { get set }
    /// The motor strengths the script shakes ask for this update.
    var controllerShakeMotors: SoundRumble { get }
    var worldAudio: WorldAudioEngine? { get set }
}
