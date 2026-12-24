// The last action sound of each target, which feeds the Action part of the formula.
// See docs/skyrim/ai/detection-events.md#the-action-sound.

public import OpenSkyFormatsESM
import OpenSkyPerceptionInterface

/// The sound of a swing, a shot, or a cast, and how long it still counts.
struct ActionSound {
    /// `fActorAlertSoundTimer`.
    static let seconds: Float = 5

    var level: Float
    var secondsLeft = Self.seconds
}

extension PerceptionRuntime {
    /// `owner` swung, shot, or cast with this sound level. It replaces the last one.
    public func noteActionSound(owner: ReferenceKey, level: Float) {
        guard level.isFinite, level >= 0 else { return }
        actionSounds[owner] = ActionSound(level: level)
    }

    /// `caster` started a cast at `feet`: a sound event, and an action sound. A record level
    /// that no name stands for sounds at 0, and still replaces the last event.
    public func noteCast(by caster: ReferenceKey, level: UInt32, at feet: SIMD3<Float>) {
        let sound = DetectionSoundLevel(rawValue: level).map(settings.actionSound(for:)) ?? 0
        noteSoundEvent(owner: caster, level: sound, at: feet)
        noteActionSound(owner: caster, level: sound)
    }

    /// The level `owner` still sounds at.
    func actionSound(of owner: ReferenceKey) -> Float {
        actionSounds[owner]?.level ?? 0
    }

    /// A target in the middle of a swing keeps the sound of the swing new.
    func noteSwingSounds() {
        for target in targets where target.traits.actionSound > 0 {
            noteActionSound(owner: target.key, level: target.traits.actionSound)
        }
    }

    func ageActionSounds() {
        for key in Array(actionSounds.keys) {
            actionSounds[key]?.secondsLeft -= Self.fixedStepSeconds
        }
        actionSounds = actionSounds.filter { $0.value.secondsLeft > 0 }
    }
}
