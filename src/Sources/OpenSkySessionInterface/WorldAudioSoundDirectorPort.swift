public import OpenSkyAudio
public import OpenSkyFormatsESM
public import OpenSkyWorldInterface

/// What the world adapters use of `WorldAudioSoundDirector`.
public protocol WorldAudioSoundDirectorPort: AnyObject {
    func actorLoopNames(of actor: ReferenceKey) -> [String]
    func fadeOutScriptSound(_ id: Int32, seconds: Float)
    func forcePlaySound(formID: FormID, position: SIMD3<Float>)
    func handleAmbienceContext(_ context: AmbienceContext)
    func handleInteraction(_ event: InteractionEvent)
    func handleInteractionAnimation(_ event: InteractionAnimationEvent)
    /// Whether `base` is an `ASPC`, so a placed reference of it is an acoustic space box.
    func isAcousticSpace(_ base: UInt32) -> Bool
    func isScriptSoundPlaying(_ id: Int32) -> Bool
    /// Plays flat, with no place in the world, as the interface's sounds do.
    func playInterfaceSound(formID: FormID)
    @discardableResult func playSplashSound(
        editorID: String, at position: SIMD3<Float>, volume: Float
    ) -> Bool
    @discardableResult func playAnimationSound(
        editorID: String,
        source: ReferenceKey,
        node: String?,
        at position: SIMD3<Float>?
    ) -> Bool
    func playScriptSound(formID: FormID, at position: SIMD3<Float>, waitToken: UInt64?) -> Int32
    @discardableResult func playSound(
        formID: FormID,
        source: ReferenceKey,
        at position: SIMD3<Float>
    ) -> Bool
    func playSoundType(_ type: UInt32, actor: ReferenceKey, at position: SIMD3<Float>) -> Bool
    func endAnimationSounds(source: ReferenceKey)
    func releaseAnimationSound(editorID: String, source: ReferenceKey)
    func retireScriptSounds() -> [UInt64: Bool]
    func setScriptSoundVolume(_ id: Int32, _ volume: Float)
    func stopAnimationSound(editorID: String, source: ReferenceKey)
    func stopScriptSound(_ id: Int32)
    func stopSound(formID: FormID, source: ReferenceKey)
}

/// The default arguments a protocol requirement cannot carry.
extension WorldAudioSoundDirectorPort {
    @discardableResult public func playScriptSound(
        formID: FormID,
        at position: SIMD3<Float>
    ) -> Int32 {
        playScriptSound(formID: formID, at: position, waitToken: nil)
    }
}
