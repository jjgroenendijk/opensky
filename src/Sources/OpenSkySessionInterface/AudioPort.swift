public import OpenSkyAudio
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyWorldInterface

/// What the world adapters use of `AudioCoordinator`.
public protocol AudioPort: AnyObject {
    associatedtype WorldAudioSoundDirector: WorldAudioSoundDirectorPort
    associatedtype WorldMusicDirector: WorldMusicDirectorPort
    var assets: AudioAssetLoader? { get }
    var audioEnabled: Bool { get set }
    var audioMasterVolume: Float { get set }
    var engine: WorldAudioEngine? { get }
    var musicDirector: WorldMusicDirector? { get }
    var outputMuted: Bool { get set }
    /// The audio menu value of the sound category with this settings key.
    func setCategoryMenuValue(_ value: Float, categoryKey: String)
    var soundDirector: WorldAudioSoundDirector? { get }
    func speak(
        _ paths: [String], speaker: ReferenceKey, options: SpokenLineOptions,
        onEvent: ((SpokenLineEvent) -> Void)?
    )
    func stopSpeaking(_ speaker: ReferenceKey)
    /// Whether `speaker` is saying or loading a line.
    func isSpeaking(_ speaker: ReferenceKey) -> Bool
    /// The voice file `speaker` says now, or nil when it says none.
    func speechMoment(of speaker: ReferenceKey) -> SpeechMoment?
    /// Whether a line of `speaker` with `options` may start this far from the listener.
    func isInVoiceRange(_ speaker: ReferenceKey, options: SpokenLineOptions) -> Bool
    /// The lines said now and the newest ones that ended, for `state speech`.
    var speechReadout: SpeechReadout { get }
    func updateFootstepSets(armatures: [FormID])
}

/// The default arguments a protocol requirement cannot carry.
extension AudioPort {
    public func speak(_ paths: [String], speaker: ReferenceKey, options: SpokenLineOptions) {
        speak(paths, speaker: speaker, options: options, onEvent: nil)
    }

    /// `NASD`, the sound of a use key that did nothing.
    public func playFailedSound(from inventory: some InventoryPort) {
        guard
            let sounds = inventory.runtime?.inventory.baselines.items.soundDefaults,
            let sound = sounds.noActivation
        else { return }
        soundDirector?.playInterfaceSound(formID: sound)
    }
}
