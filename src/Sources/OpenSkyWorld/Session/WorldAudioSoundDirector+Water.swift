// The water ambience: one water type's open sound around the listener, in two copies
// whose levels follow how many wet points are near. The sampling rule is pure
// (`WaterSoundSampler`). See docs/formats/water.md#water-sound.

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
        guard let frame, frame.isExterior, sfxEnabled, engine.isRunning else {
            fadeOutWaterCopies()
            water.sound = nil
            water.sampler = WaterSoundSampler()
            return
        }
        if
            let next = frame.water,
            next.sound != water.sound || next.hasFirstCopy != water.hasFirstCopy
        {
            fadeOutWaterCopies()
            water.sound = next.sound
            water.hasFirstCopy = next.hasFirstCopy
        }
        guard
            let sound = water.sound,
            let descriptor = soundStore?.descriptor(sound),
            let radius = soundRadius(descriptor), radius > 0
        else { return }
        let count = water.sampler.step(
            listener: frame.listener, radius: radius, wetGround: frame.wetGround
        )
        guard count > 0, let position = water.sampler.position else {
            fadeOutWaterCopies()
            return
        }
        let levels = WaterSoundSampler.levels(count: count, hasFirstCopy: water.hasFirstCopy)
        let step = WaterCopyStep(descriptor: descriptor, position: position, deltaTime: deltaTime)
        if let level = levels.first {
            stepWaterCopy(\.first, level: level, step)
        }
        stepWaterCopy(\.second, level: levels.second, step)
    }

    /// Starts the copy when missing, else moves it and sets its level under the fade in.
    private func stepWaterCopy(
        _ slot: WritableKeyPath<WaterAmbience, WaterAmbience.Copy?>, level: Float,
        _ step: WaterCopyStep
    ) {
        let (descriptor, position, deltaTime) = (step.descriptor, step.position, step.deltaTime)
        let loops = Self.loops(descriptor)
        guard var copy = water[keyPath: slot] else {
            nextLoopToken += 1
            let token = nextLoopToken
            water[keyPath: slot] = WaterAmbience.Copy(token: token)
            playback.playResolved(
                id: descriptor.formID, at: position, kind: "water sound", loops: loops
            ) { [weak self] sourceID in
                guard let self, water[keyPath: slot]?.token == token else { return false }
                engine.fadeSource(id: sourceID, to: 0, overSeconds: 0)
                water[keyPath: slot]?.sourceID = sourceID
                return true
            }
            return
        }
        copy.age += deltaTime
        if let id = copy.sourceID {
            let fadeIn = min(copy.age / Self.waterFadeInSeconds, 1)
            engine.moveSource(id: id, to: position)
            engine.fadeSource(id: id, to: level * fadeIn, overSeconds: 0)
        }
        water[keyPath: slot] = copy
    }

    private func fadeOutWaterCopies() {
        for copy in [water.first, water.second].compactMap(\.self) {
            if let id = copy.sourceID {
                engine.fadeOutAndStopSource(id: id, overSeconds: Self.waterFadeOutSeconds)
            }
        }
        water.first = nil
        water.second = nil
    }

    /// The source ids of the water copies that play, for the readout and tests.
    public var waterSourceIDs: [Int] {
        [water.first?.sourceID, water.second?.sourceID].compactMap(\.self)
    }
}
