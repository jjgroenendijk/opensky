// The water ambience: one water type's open sound around the listener, in two copies
// whose levels follow how many wet points are near. The sampling rule is pure
// (`WaterSoundSampler`). See docs/skyrim/formats/water.md#water-sound.

public import OpenSkyAudio
public import OpenSkyFormatsESM
import simd

/// The water sound that plays and its two copies.
struct WaterAmbience {
    struct Copy {
        var token: Int
        var sourceID: Int?
        /// Seconds since the copy started, for its fade in.
        var age: Float = 0
    }

    var sampler = WaterSoundSampler()
    var sound: FormID?
    var hasFirstCopy = false
    var first: Copy?
    var second: Copy?
}

/// What one frame's step of a water copy reads.
struct WaterCopyStep {
    let descriptor: SoundDescriptor
    let position: SIMD3<Float>
    let deltaTime: Float
}

extension WorldAudioSoundDirector {
    static let waterFadeInSeconds: Float = 3
    static let waterFadeOutSeconds: Float = 5

    /// The open sound of the water under the listener, from the frame's sample.
    public func updateWaterSound(_ frame: WaterSoundFrame?, deltaTime: Float) {
        WaterSounds(owner: self).update(frame, deltaTime: deltaTime)
    }

    /// The source ids of the water copies that play, for the readout and tests.
    var waterSourceIDs: [Int] {
        [water.first?.sourceID, water.second?.sourceID].compactMap(\.self)
    }
}

extension WorldAudioSoundDirector {
    /// Steps the two water copies from the frame's water sample.
    struct WaterSounds {
        unowned let owner: WorldAudioSoundDirector

        func update(_ frame: WaterSoundFrame?, deltaTime: Float) {
            guard let frame, frame.isExterior, owner.sfxEnabled, owner.engine.isRunning else {
                fadeOutWaterCopies()
                owner.water.sound = nil
                owner.water.sampler = WaterSoundSampler()
                return
            }
            if
                let next = frame.water,
                next.sound != owner.water.sound || next.hasFirstCopy != owner.water.hasFirstCopy
            {
                fadeOutWaterCopies()
                owner.water.sound = next.sound
                owner.water.hasFirstCopy = next.hasFirstCopy
            }
            guard
                let sound = owner.water.sound,
                let descriptor = owner.soundStore?.descriptor(sound),
                let radius = owner.soundRadius(descriptor), radius > 0
            else { return }
            let count = owner.water.sampler.step(
                listener: frame.listener, radius: radius, wetGround: frame.wetGround
            )
            guard count > 0, let position = owner.water.sampler.position else {
                fadeOutWaterCopies()
                return
            }
            let levels = WaterSoundSampler.levels(
                count: count,
                hasFirstCopy: owner.water.hasFirstCopy
            )
            let step = WaterCopyStep(
                descriptor: descriptor,
                position: position,
                deltaTime: deltaTime
            )
            if let level = levels.first {
                stepWaterCopy(\.first, level: level, step)
            }
            stepWaterCopy(\.second, level: levels.second, step)
        }

        /// Starts the copy when missing, else moves it and sets its level under the fade in.
        func stepWaterCopy(
            _ slot: WritableKeyPath<WaterAmbience, WaterAmbience.Copy?>, level: Float,
            _ step: WaterCopyStep
        ) {
            let (descriptor, position, deltaTime) = (step.descriptor, step.position, step.deltaTime)
            let loops = descriptor.playsAsLoop
            guard var copy = owner.water[keyPath: slot] else {
                owner.nextLoopToken += 1
                let token = owner.nextLoopToken
                owner.water[keyPath: slot] = WaterAmbience.Copy(token: token)
                owner.playback.playResolved(
                    id: descriptor.formID, at: position, kind: "owner.water sound", loops: loops
                ) { [weak owner] sourceID in
                    guard
                        let owner,
                        owner.water[keyPath: slot]?.token == token else { return false }
                    owner.engine.fadeSource(id: sourceID, to: 0, overSeconds: 0)
                    owner.water[keyPath: slot]?.sourceID = sourceID
                    return true
                }
                return
            }
            copy.age += deltaTime
            if let id = copy.sourceID {
                let fadeIn = min(copy.age / WorldAudioSoundDirector.waterFadeInSeconds, 1)
                owner.engine.moveSource(id: id, to: position)
                owner.engine.fadeSource(id: id, to: level * fadeIn, overSeconds: 0)
            }
            owner.water[keyPath: slot] = copy
        }

        func fadeOutWaterCopies() {
            for copy in [owner.water.first, owner.water.second].compactMap(\.self) {
                if let id = copy.sourceID {
                    owner.engine.fadeOutAndStopSource(
                        id: id,
                        overSeconds: WorldAudioSoundDirector.waterFadeOutSeconds
                    )
                }
            }
            owner.water.first = nil
            owner.water.second = nil
        }
    }
}
