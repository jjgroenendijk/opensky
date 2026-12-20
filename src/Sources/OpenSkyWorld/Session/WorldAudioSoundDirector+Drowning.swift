// The player's drowning sound: at 0 breath, a new clip of `NPCHumanDrowning` starts each time
// the last has ended. A clip is never stopped early. See docs/skyrim/world/walk-mode.md#drowning.

import OpenSkyAudio
import OpenSkyFormatsESM
import simd

extension WorldAudioSoundDirector {
    static let drowningSoundName = "NPCHumanDrowning"

    /// Starts the next drowning clip while `drowning`, and keeps a playing clip at the player.
    public func updateDrowningSound(drowning: Bool, at position: SIMD3<Float>) {
        if let id = drowningSourceID {
            guard engine.sources.contains(where: { $0.id == id }) else {
                drowningSourceID = nil
                drowningToken = nil
                return startDrowningClip(drowning: drowning, at: position)
            }
            engine.moveSource(id: id, to: position)
            return
        }
        startDrowningClip(drowning: drowning, at: position)
    }

    private func startDrowningClip(drowning: Bool, at position: SIMD3<Float>) {
        guard
            drowning, drowningToken == nil, sfxEnabled, engine.isRunning,
            let sound = soundStore?.resolve(named: Self.drowningSoundName)
        else { return }
        nextLoopToken += 1
        let token = nextLoopToken
        drowningToken = token
        playback.playResolved(
            id: sound.descriptor.formID, at: position, kind: "drowning sound",
            adopt: { [weak self] sourceID in
                guard let self, drowningToken == token else { return false }
                drowningSourceID = sourceID
                return true
            },
            failed: { [weak self] in
                if self?.drowningToken == token {
                    self?.drowningToken = nil
                }
            }
        )
    }
}
