// The Face Morphs readout, and the automatic face of every loaded actor: blinking, eye
// drift, and the emotion of the line a speaker says. See docs/skyrim/actors/face-morphs.md.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface

/// What `FaceMorphCoordinator` reads from the running world.
public protocol FaceMorphWorld: AnyObject {
    /// The speaker, else the actor the Talk prompt targets.
    var faceMorphSubject: FormID? { get }
    func faceMorphPlayback(for actor: FormID) -> FaceMorphPlayback?
    /// Every loaded face, for blinking.
    var faceMorphPlaybacks: [FaceMorphPlayback] { get }
    /// The fear, combat, and mood state the face of `actor` shows.
    func faceMood(of actor: FormID) -> FaceMoodInput
}

extension FaceMorphWorld {
    public func faceMood(of _: FormID) -> FaceMoodInput {
        .calm
    }
}

public final class FaceMorphCoordinator {
    /// An emotion on one face, until an animation time, or until cleared. After that
    /// its value falls back, and the entry goes when it has.
    private struct HeldEmotion {
        let emotion: TopicInfo.ResponseEmotion
        var speaking: SpeakingEmotion
        var until: Float?
        var isSettling = false
    }

    /// One face's automatic state between frames.
    private struct FaceState {
        var nextBlink: Float
        var blinkStart: Float?
        /// The expression weights on screen, easing toward the goal.
        var shown: [String: Float] = [:]
    }

    weak let world: (any FaceMorphWorld)?
    public let settings: FaceAnimationSettings
    public var automaticBlinkingEnabled = true
    public var dialogueExpressionsEnabled = true
    public var eyeMovementEnabled = true
    /// A number in 0 ..< 1 for blink gaps. A test fixes it.
    var random: () -> Float = { [stream = RandomStream(seed: 0x4641_4345)] in
        stream.float(in: 0 ..< 1)
    }

    private var emotions: [FormID: HeldEmotion] = [:]
    /// The emotion of each actor a scene holds.
    private var sceneEmotions: [FormID: (emotion: TopicInfo.ResponseEmotion, value: UInt32)] = [:]
    private var faces: [FormID: FaceState] = [:]
    private var lastTick: Float?

    /// `settings` gives the persisted blinking, expression, and eye switches.
    public init(
        world: (any FaceMorphWorld)? = nil,
        settings: PlayerSettingsStore? = nil,
        animation: FaceAnimationSettings = .vanilla
    ) {
        self.settings = animation
        self.world = world
        if let settings {
            automaticBlinkingEnabled = settings.bool(.characterBlinking)
            dialogueExpressionsEnabled = settings.bool(.characterDialogueExpressions)
            eyeMovementEnabled = settings.bool(.characterEyeMovement)
        }
    }

    private var selectedPlayback: FaceMorphPlayback? {
        guard let world, let actor = world.faceMorphSubject else { return nil }
        return world.faceMorphPlayback(for: actor)
    }

    /// Shows `emotion` on `actor`'s face while it speaks. With `seconds`, it ends on its
    /// own.
    public func showEmotion(
        _ emotion: TopicInfo.ResponseEmotion, value: UInt32, on actor: FormID,
        now: Float, seconds: Float? = nil
    ) {
        emotions[actor] = HeldEmotion(
            emotion: emotion, speaking: SpeakingEmotion(base: value),
            until: seconds.map { now + max($0, 0) }
        )
    }

    /// Ends the line on `actor`'s face. The value then falls back over the next ticks.
    public func clearEmotion(on actor: FormID) {
        emotions[actor]?.isSettling = true
    }

    /// While a scene holds the actor, the emotion of its last line stays after the line.
    public func setSceneEmotion(
        _ emotion: TopicInfo.ResponseEmotion?, value: UInt32, on actor: FormID
    ) {
        sceneEmotions[actor] = emotion.map { ($0, value) }
        if emotion == nil {
            clearEmotion(on: actor)
        }
    }

    /// The emotion the face shows: that of the last line, else that of the scene. In a
    /// fight only a line that is being said counts.
    func speaking(
        _ actor: FormID, mood: FaceMoodInput
    ) -> (emotion: TopicInfo.ResponseEmotion, value: UInt32)? {
        let line = emotions[actor].map { ($0.emotion, UInt32($0.speaking.value)) }
        if mood.isInCombat || mood.isAttacking {
            return emotions[actor]?.isSettling == false ? line : nil
        }
        if let line, line.0 != .neutral {
            return line
        }
        return sceneEmotions[actor].flatMap { $0.emotion == .neutral ? nil : $0 }
    }

    public var emotionValues: [FormID: Int] {
        emotions.mapValues(\.speaking.value)
    }

    private func advanceEmotions(now: Float, elapsed: Float) {
        for actor in emotions.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            guard var held = emotions[actor] else { continue }
            if let until = held.until, until <= now {
                held.isSettling = true
            }
            if held.isSettling {
                let falls = held.speaking.settle(settings: settings.speakingEmotion)
                emotions[actor] = falls || sceneEmotions[actor] != nil ? held : nil
                continue
            }
            held.speaking.speak(
                elapsed: elapsed, settings: settings.speakingEmotion, unit: random
            )
            emotions[actor] = held
        }
    }

    /// Sets every loaded face's automatic weights for animation time `now`.
    public func tick(now: Float) {
        let elapsed = lastTick.map { max(now - $0, 0) } ?? 0
        lastTick = now
        advanceEmotions(now: now, elapsed: elapsed)
        var next: [FormID: FaceState] = [:]
        for playback in world?.faceMorphPlaybacks ?? [] {
            let actor = playback.actor
            var face = faces[actor] ?? FaceState(nextBlink: now + blinkDelay())
            let held = emotions[actor]
            let mood = world?.faceMood(of: actor) ?? .calm
            let goal = dialogueExpressionsEnabled
                ? FacialMoodRules.goal(mood, speaking: speaking(actor, mood: mood)) : [:]
            let step = FacialMoodRules.rate(toward: goal) * elapsed
            face.shown = FacialExpressionCore.ease(face.shown, toward: goal, step: step)
            let eyes = eyeMovementEnabled ? FacialExpressionCore.eyeWeights(
                eyeOffset(of: actor, held: held, now: now), settings: settings
            ) : [:]
            let blink = automaticBlinkingEnabled ? blinkClosure(of: &face, now: now) : 0
            playback.setExpressionWeights(
                FacialExpressionCore.weights(emotion: face.shown, eyes: eyes, blink: blink)
            )
            next[actor] = face
        }
        faces = next
    }

    private func blinkDelay() -> Float {
        HeadTrackingCore.lerp(settings.blinkDelayMin, settings.blinkDelayMax, random())
    }

    private func blinkClosure(of face: inout FaceState, now: Float) -> Float {
        if face.blinkStart == nil, now >= face.nextBlink {
            face.blinkStart = now
        }
        guard let start = face.blinkStart else { return 0 }
        let elapsed = now - start
        if elapsed >= settings.blinkDownTime + settings.blinkUpTime {
            face.blinkStart = nil
            face.nextBlink = now + blinkDelay()
            return 0
        }
        return FacialExpressionCore.blinkClosure(elapsed: elapsed, settings: settings)
    }

    private func eyeOffset(of actor: FormID, held: HeldEmotion?, now: Float) -> HeadLook {
        let interval = settings.eyePickNewOffset
        let spread = Float(actor.rawValue % 1000) / 1000 * max(interval, 0)
        return FacialExpressionCore.eyeOffset(
            at: now + spread, seed: actor.rawValue,
            range: settings.eyeRange(for: held?.emotion), interval: interval
        )
    }
}

extension FaceMorphCoordinator {
    var faceMorphSnapshot: FaceMorphControlSnapshot {
        guard let playback = selectedPlayback else { return .empty }
        return FaceMorphControlSnapshot(
            actor: playback.actor,
            pairedPaths: playback.pairedPaths,
            associationMisses: playback.misses.map { "\($0.headPart): \($0.reason)" },
            unknownTargetCount: playback.unknownTargetCount
        )
    }

    func setFaceMorphWeight(_ weight: Float, target: String) {
        selectedPlayback?.setWeight(weight, for: target)
    }
}
