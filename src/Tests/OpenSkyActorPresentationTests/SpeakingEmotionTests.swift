// The speaking emotion value: the roll range, when a roll happens, and the fall
// after the line.

@testable import OpenSkyActorPresentation
@testable import OpenSkyFormatsESM
import OpenSkyFormatsTesting
import OpenSkyGameData
import Testing

@MainActor
struct SpeakingEmotionTests {
    private let settings = SpeakingEmotionSettings()

    @Test func theRangeClampsTheHighEndOnlyWhenTheLowEndIsNotBelowZero() {
        #expect(SpeakingEmotion(base: 60).range(settings) == 0 ..< 100)
        var wide = settings
        wide.minDeltaPercent = 150
        #expect(SpeakingEmotion(base: 60).range(wide) == 0 ..< 120)
        var narrow = settings
        narrow.minDeltaPercent = 50
        narrow.maxDeltaPercent = 50
        #expect(SpeakingEmotion(base: 40).range(narrow) == 20 ..< 60)
    }

    @Test func aRollNeedsTheListenValueAndARunOutTimer() {
        var loud = SpeakingEmotion(base: 80)
        loud.speak(elapsed: 10, settings: settings) { 0.5 }
        #expect(loud.value == 80)

        var neutral = SpeakingEmotion(base: 50)
        neutral.speak(elapsed: 0, settings: settings) { 0.9 }
        #expect(neutral.value == 90)
        #expect(neutral.timer == 1.5)
        neutral.speak(elapsed: 10, settings: settings) { 0.1 }
        #expect(neutral.value == 90)
    }

    @Test func aRollBackToTheListenValueWaitsForTheTimer() {
        var emotion = SpeakingEmotion(base: 50)
        emotion.speak(elapsed: 0, settings: settings) { 0.5 }
        #expect(emotion.value == 50)
        emotion.speak(elapsed: 1, settings: settings) { 0.2 }
        #expect(emotion.value == 50)
        emotion.speak(elapsed: 1, settings: settings) { 0.2 }
        #expect(emotion.value == 20)
    }

    @Test func afterTheLineAHighValueFallsAndALowOneStays() {
        var high = SpeakingEmotion(base: 75)
        high.settle(settings: settings)
        #expect(high.value == 65)
        for _ in 0 ..< 3 {
            high.settle(settings: settings)
        }
        #expect(high.value == 50)
        var low = SpeakingEmotion(base: 20)
        low.settle(settings: settings)
        #expect(low.value == 20)
    }

    /// The emotion outlives its line, in and out of a scene, until the conversation ends.
    @Test func theCoordinatorRollsDuringALineAndKeepsTheEmotionAfterwards() {
        let coordinator = FaceMorphCoordinator()
        coordinator.random = { 0.8 }
        let actor = FormID(0x14)
        coordinator.showEmotion(.happy, value: 50, on: actor, now: 0, seconds: 2)
        coordinator.tick(now: 0)
        coordinator.tick(now: 1)
        #expect(coordinator.emotionValues[actor] == 80)
        coordinator.tick(now: 2)
        #expect(coordinator.emotionValues[actor] == 70)
        coordinator.tick(now: 2.1)
        coordinator.tick(now: 2.2)
        coordinator.tick(now: 60)
        #expect(
            coordinator.speaking(actor, mood: .calm)
                == FaceEmotion(.happy, value: 50, isAfterLine: true)
        )
        coordinator.showEmotion(.sad, value: 30, on: actor, now: 61)
        #expect(coordinator.speaking(actor, mood: .calm) == FaceEmotion(.sad, value: 30))
        coordinator.endLine(on: actor)
        #expect(coordinator.speaking(actor, mood: .calm)?.isAfterLine == true)
        coordinator.clearEmotion(on: actor)
        #expect(coordinator.emotionValues.isEmpty)
    }

    /// In a scene the emotion of the last line stays after the line. The scene emotion shows
    /// before the first line and after a neutral one, and both go when the actor leaves.
    @Test func aSceneKeepsTheEmotionOfTheLastLine() {
        let coordinator = FaceMorphCoordinator()
        let actor = FormID(0x14)
        coordinator.setSceneEmotion(.sad, value: 60, on: actor)
        let silent = FaceEmotion(.sad, value: 60, isAfterLine: true)
        #expect(coordinator.speaking(actor, mood: .calm) == silent)
        #expect(coordinator.speaking(actor, mood: FaceMoodInput(isInCombat: true)) == nil)

        coordinator.showEmotion(.happy, value: 40, on: actor, now: 0, seconds: 1)
        #expect(coordinator.speaking(actor, mood: FaceMoodInput(isInCombat: true)) != nil)
        for now in [Float(1), 2, 3] {
            coordinator.tick(now: now)
        }
        #expect(coordinator.speaking(actor, mood: .calm)?.emotion == .happy)

        coordinator.showEmotion(.neutral, value: 50, on: actor, now: 4, seconds: 1)
        #expect(coordinator.speaking(actor, mood: .calm) == FaceEmotion(.sad, value: 60))
        coordinator.setSceneEmotion(.neutral, value: 0, on: actor)
        let neutral = coordinator.speaking(actor, mood: .calm)
        #expect(neutral?.emotion == .neutral, "a neutral line hides the mood")
        #expect(FacialMoodRules.goal(FaceMoodInput(mood: 3), speaking: neutral).isEmpty)
        coordinator.setSceneEmotion(nil, value: 0, on: actor)
        coordinator.tick(now: 5)
        #expect(coordinator.speaking(actor, mood: .calm) == nil)
        #expect(coordinator.emotionValues.isEmpty)
    }

    @Test func thePluginSettingsReplaceTheDefaults() throws {
        let file = try GameSettingFixture.plugin(settings: [
            "fGameplayiSpeakingEmotionMinDeltaChange": .float(20),
            "fGameplayiSpeakingEmotionMaxDeltaChange": .float(40),
            "fGameplaySpeakingEmotionMinChangeValue": .float(3)
        ])
        let resolved = FaceAnimationSettings
            .resolve(store: GameSettingStore(plugins: [("F.esp", file)])).speakingEmotion
        #expect(resolved.minDeltaPercent == 20 && resolved.maxDeltaPercent == 40)
        #expect(resolved.changeSecondsMin == 3)
    }
}
