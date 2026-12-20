// The sounds placed references play where they stand, such as a light's `SNAM`. A sound
// starts once and does not follow its reference; it fades out over 1 second when its
// reference no longer asks for it. See docs/skyrim/formats/lighting.md.

public import OpenSkyAudio
import OpenSkyFormatsESM
import simd

extension WorldAudioSoundDirector {
    static let placedSoundFadeSeconds: Float = 1

    /// Brings the placed sounds in line with `sources`: a new one starts, one no
    /// longer wanted or with another descriptor fades out.
    public func updatePlacedSounds(_ sources: [PlacedSoundSource]) {
        let enabled = sfxEnabled && engine.isRunning
        var wanted: [ReferenceKey: PlacedSoundSource] = [:]
        if enabled {
            for source in sources where wanted[source.key] == nil {
                wanted[source.key] = source
            }
        }
        for (key, sound) in placedSounds where wanted[key]?.sound != sound {
            stopPlacedSound(key)
        }
        for source in wanted.values.sorted(by: { $0.key < $1.key })
            where placedSounds[source.key] == nil
        {
            startPlacedSound(source)
        }
    }

    private func startPlacedSound(_ source: PlacedSoundSource) {
        guard let descriptor = soundStore?.descriptor(source.sound) else {
            lastSFXError = "no SNDR \(source.sound)"
            return
        }
        placedSounds[source.key] = source.sound
        let loops = descriptor.playsAsLoop
        nextLoopToken += 1
        let token = nextLoopToken
        placedSoundTokens[source.key] = token
        playback.playResolved(
            id: descriptor.formID, at: source.position, kind: "placed sound", loops: loops
        ) { [weak self] sourceID in
            guard let self, placedSoundTokens[source.key] == token else { return false }
            placedSoundSourceIDs[source.key] = sourceID
            return true
        }
    }

    private func stopPlacedSound(_ key: ReferenceKey) {
        placedSounds[key] = nil
        placedSoundTokens[key] = nil
        if let sourceID = placedSoundSourceIDs.removeValue(forKey: key) {
            engine.fadeOutAndStopSource(id: sourceID, overSeconds: Self.placedSoundFadeSeconds)
        }
    }
}
