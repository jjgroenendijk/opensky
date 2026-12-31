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
    /// Whether the eyes of `actor` move on their own now: the player's always do, an NPC's
    /// while its head has a target.
    func eyesDrift(on actor: FormID) -> Bool
}

extension FaceMorphWorld {
    public func faceMood(of _: FormID) -> FaceMoodInput {
        .calm
    }

    public func eyesDrift(on _: FormID) -> Bool {
        true
    }
}

public final class FaceMorphCoordinator {
    /// The emotion of the actor's last line. It stays after the line, and goes when the next
    /// line sets another or the conversation ends.
    private struct HeldEmotion {
        let emotion: TopicInfo.ResponseEmotion
        var speaking: SpeakingEmotion
        /// When the line ends. Nil until `endLine`.
        var until: Float?
        var isAfterLine = false
    }

    /// One face's automatic state between frames.
    private struct FaceState {
        var nextBlink: Float
        var blinkStart: Float?
        /// The expression weights on screen, easing toward the goal.
        var shown: [String: Float] = [:]
        var eyes = EyeDrift()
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

    /// The same for the eyes, which a blink gap must not shift.
    var eyeRandom: () -> Float = { [stream = RandomStream(seed: 0x4559_4553)] in
        stream.float(in: 0 ..< 1)
    }

    private var emotions: [FormID: HeldEmotion] = [:]
    /// The emotion of each actor a scene holds.
    private var sceneEmotions: [FormID: FaceEmotion] = [:]
    private var faces: [FormID: FaceState] = [:]
    private var lastTick: Float?
    /// The seconds a paused menu gave a face beside the animation time.
    private var menuSeconds: [FormID: Float] = [:]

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

    /// The line of `actor` is over. Its emotion stays, and the value falls back over the
    /// next ticks.
    public func endLine(on actor: FormID) {
        emotions[actor]?.isAfterLine = true
    }

    /// The conversation of `actor` ended, and the emotion of its last line with it.
    public func clearEmotion(on actor: FormID) {
        emotions[actor] = nil
    }

    public func setSceneEmotion(
        _ emotion: TopicInfo.ResponseEmotion?, value: UInt32, on actor: FormID
    ) {
        sceneEmotions[actor] = emotion.map { FaceEmotion($0, value: value) }
        if emotion == nil {
            clearEmotion(on: actor)
        }
    }

    /// The emotion the face shows: that of the last line, else that of the scene. In a
    /// fight only a line that is being said counts. A spoken line stays an emotion when it
    /// and the scene are neutral, because the mood shows only while the actor is silent.
    func speaking(
        _ actor: FormID, mood: FaceMoodInput
    ) -> FaceEmotion? {
        let line = emotions[actor].map { held in
            FaceEmotion(
                held.emotion, value: UInt32(held.speaking.value), isAfterLine: held.isAfterLine
            )
        }
        if mood.isInCombat || mood.isAttacking {
            return line?.isAfterLine == false ? line : nil
        }
        if let line, line.emotion != .neutral {
            return line
        }
        let isSilent = line?.isAfterLine != false
        guard var scene = sceneEmotions[actor], scene.emotion != .neutral else {
            return isSilent ? nil : line
        }
        scene.isAfterLine = isSilent
        return scene
    }

    public var emotionValues: [FormID: Int] {
        emotions.mapValues(\.speaking.value)
    }

    private func advanceEmotion(of actor: FormID, now: Float, elapsed: Float) {
        guard var held = emotions[actor] else { return }
        if let until = held.until, until <= now {
            held.isAfterLine = true
        }
        if held.isAfterLine {
            held.speaking.settle(settings: settings.speakingEmotion)
        } else {
            held.speaking.speak(
                elapsed: elapsed, settings: settings.speakingEmotion, unit: random
            )
        }
        emotions[actor] = held
    }

    /// Sets every loaded face's automatic weights for animation time `now`.
    public func tick(now: Float) {
        let elapsed = lastTick.map { max(now - $0, 0) } ?? 0
        lastTick = now
        for actor in emotions.keys.sorted(by: { $0.rawValue < $1.rawValue }) {
            advanceEmotion(of: actor, now: now + menuSeconds[actor, default: 0], elapsed: elapsed)
        }
        let playbacks = world?.faceMorphPlaybacks ?? []
        for playback in playbacks {
            advance(playback, now: now + menuSeconds[playback.actor, default: 0], elapsed: elapsed)
        }
        let loaded = Set(playbacks.map(\.actor))
        faces = faces.filter { loaded.contains($0.key) }
    }

    /// One paused frame of a menu that keeps the face of `actor` alive, such as the race menu:
    /// that face gets `seconds` of real time, and every other face stands still.
    public func tickInMenu(_ actor: FormID, seconds: Float) {
        guard seconds > 0, let lastTick else { return }
        menuSeconds[actor, default: 0] += seconds
        let now = lastTick + menuSeconds[actor, default: 0]
        advanceEmotion(of: actor, now: now, elapsed: seconds)
        for playback in world?.faceMorphPlaybacks ?? [] where playback.actor == actor {
            advance(playback, now: now, elapsed: seconds)
        }
    }

    private func advance(_ playback: FaceMorphPlayback, now: Float, elapsed: Float) {
        let actor = playback.actor
        var face = faces[actor] ?? FaceState(nextBlink: now + blinkDelay())
        let mood = world?.faceMood(of: actor) ?? .calm
        let goal = dialogueExpressionsEnabled
            ? FacialMoodRules.goal(mood, speaking: speaking(actor, mood: mood)) : [:]
        let step = FacialMoodRules.rate(toward: goal) * elapsed
        face.shown = FacialExpressionCore.ease(face.shown, toward: goal, step: step)
        let blink = automaticBlinkingEnabled ? blinkClosure(of: &face, now: now) : 0
        playback.setExpressionWeights(
            FacialExpressionCore.weights(emotion: face.shown, blink: blink),
            eyes: eyeShapes(of: &face, on: actor, elapsed: elapsed)
        )
        faces[actor] = face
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

    /// Eyes without a target stand still with their offset and timer, and go on from there.
    private func eyeShapes(
        of face: inout FaceState, on actor: FormID, elapsed: Float
    ) -> FaceEyeShapes {
        guard eyeMovementEnabled else { return .free }
        guard world?.eyesDrift(on: actor) == true else { return .held }
        face.eyes.advance(
            elapsed, showing: face.shown, settings: settings, random: eyeRandom
        )
        return .driven(face.eyes.weights(settings: settings))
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
