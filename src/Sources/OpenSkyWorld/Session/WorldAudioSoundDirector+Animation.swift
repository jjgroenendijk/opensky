// Sounds a clip annotation names by `SNDR` or `SOUN` editor ID (`SoundPlay.<editor ID>`). A looping
// descriptor keeps playing until the same source sends `SoundStop` for it.
// See docs/skyrim/animation/animation-events.md.

import Foundation
import OpenSkyAudio
public import OpenSkyFormatsESM
import simd

/// One looping animation sound: who started it, and which descriptor.
struct AnimationSoundKey: Hashable {
    let source: ReferenceKey
    /// Lowercased, because annotation and record case differ.
    let editorID: String
}

extension WorldAudioSoundDirector {
    /// Plays the named sound at `position`. False when no sound has the name.
    @discardableResult
    public func playAnimationSound(
        editorID: String, source: ReferenceKey, at position: SIMD3<Float>
    ) -> Bool {
        guard let descriptor = descriptor(editorID: editorID) else {
            lastSFXError = "no sound named \(editorID)"
            return false
        }
        guard sfxEnabled, engine.isRunning else { return true }
        guard descriptor.playsAsLoop else {
            playback.playResolved(id: descriptor.formID, at: position, kind: "animation sound")
            return true
        }
        let key = AnimationSoundKey(source: source, editorID: editorID.lowercased())
        stopAnimationLoop(key)
        nextLoopToken += 1
        let token = nextLoopToken
        animationLoopTokens[key] = token
        playback.playResolved(
            id: descriptor.formID, at: position, kind: "animation loop", loops: true
        ) { [weak self] sourceID in
            guard let self, animationLoopTokens[key] == token else { return false }
            animationLoopSourceIDs[key] = sourceID
            return true
        }
        return true
    }

    /// Plays the named one-shot at `position` at `volume`, 0 to 1, such as an actor's fall
    /// into water. False when no sound has the name.
    @discardableResult
    public func playSplashSound(
        editorID: String,
        at position: SIMD3<Float>,
        volume: Float
    ) -> Bool {
        guard let descriptor = descriptor(editorID: editorID) else {
            lastSFXError = "no sound named \(editorID)"
            return false
        }
        guard sfxEnabled, engine.isRunning else { return true }
        let level = min(max(volume.isFinite ? volume : 0, 0), 1)
        playback.playResolved(
            id: descriptor.formID, at: position, kind: "splash sound"
        ) { [weak self] sourceID in
            self?.engine.fadeSource(id: sourceID, to: level, overSeconds: 0)
            return true
        }
        return true
    }

    /// Plays the descriptor `formID` for `source`; a loop runs until `stopSound`.
    @discardableResult
    public func playSound(formID: FormID, source: ReferenceKey, at position: SIMD3<Float>) -> Bool {
        guard let editorID = soundStore?.descriptor(formID)?.editorID else {
            lastSFXError = "no SNDR \(formID)"
            return false
        }
        return playAnimationSound(editorID: editorID, source: source, at: position)
    }

    public func stopSound(formID: FormID, source: ReferenceKey) {
        guard let editorID = soundStore?.descriptor(formID)?.editorID else { return }
        stopAnimationSound(editorID: editorID, source: source)
    }

    /// Ends the loop of `editorID` that `source` started. A loop still loading never starts.
    public func stopAnimationSound(editorID: String, source: ReferenceKey) {
        stopAnimationLoop(AnimationSoundKey(source: source, editorID: editorID.lowercased()))
    }

    /// Lets the loop of `editorID` that `source` started finish its pass, then end.
    public func releaseAnimationSound(editorID: String, source: ReferenceKey) {
        let key = AnimationSoundKey(source: source, editorID: editorID.lowercased())
        animationLoopTokens[key] = nil
        if let sourceID = animationLoopSourceIDs.removeValue(forKey: key) {
            engine.releaseSource(id: sourceID)
        }
    }

    /// How many animation loops play, for the readout and tests.
    var animationLoopCount: Int {
        animationLoopSourceIDs.count
    }

    private func stopAnimationLoop(_ key: AnimationSoundKey) {
        animationLoopTokens[key] = nil
        if let sourceID = animationLoopSourceIDs.removeValue(forKey: key) {
            engine.stopSource(id: sourceID)
        }
    }

    /// The descriptor a sound name plays, through an `SNDR` or a `SOUN` editor ID.
    private func descriptor(editorID: String) -> SoundDescriptor? {
        soundStore?.resolve(named: editorID)?.descriptor
    }
}

extension SoundDescriptor {
    /// True for a looping descriptor, including both envelope loops.
    var playsAsLoop: Bool {
        switch looping {
        case .some(.loop), .some(.envelopeFast), .some(.envelopeSlow): true
        default: false
        }
    }
}
