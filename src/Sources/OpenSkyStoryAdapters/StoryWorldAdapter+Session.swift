// `StoryWorldAdapter` built over the started session: it registers its frame steps and
// session events as it is built (docs/opensky/decisions/session-scope.md).

public import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyConditions
import OpenSkyCrime
import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMenusInterface
import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkyRendering
import OpenSkyRuntimeState
public import OpenSkyScriptingInterface
import OpenSkySessionInterface
public import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState

extension StoryWorldAdapter {
    /// Without a stage, as in a test, it registers nothing.
    public convenience init(
        game: some StoryWorldHosts,
        stage: SessionStage?,
        now: @escaping () -> Date
    ) {
        self.init(game: game, now: now)
        guard let stage else { return }
        frames.registerStory(stage: stage)
    }

    /// The story half of the Papyrus bridge's natives; the scope fills them as it builds
    /// the bridge.
    public func fillStoryNatives(
        _ story: inout PapyrusStoryNatives, _ session: inout PapyrusSessionNatives
    ) {
        quests.fillStoryNatives(&story, &session)
    }
}

extension StoryFrameSteps {
    /// One frame of scene time. Scenes stand still while a menu pauses the game.
    func runScenes(delta: Float) {
        guard delta > 0 else { return }
        state.advanceSceneTime(by: delta)
        sceneLines.run(sceneFacing.runTurning(hosts.scenes.tick))
        ambientTalk.dropEndedTargets()
        sceneLines.showSceneEmotions(hosts.scenes.sceneEmotions())
    }

    func registerStory(stage: SessionStage) {
        let provider = stage.data
        let gameSession = stage.gameSession
        // The quest store's space, so a DLC scene names its quest as the runtime does.
        let questStore = provider.questStore
        state.persistentReferences = provider.persistentReferences
        if
            let dialogue = provider.dialogueStore,
            let files = hosts.audioFileSystem
        {
            let locator = VoiceLineLocator(dialogue: dialogue, quests: questStore)
            state.voiceLocator = locator
            state.voiceTimer = SceneVoiceTimer(
                locator: locator, read: { try files.contents(forPath: $0) }
            )
        }
        gameSession.worldTick.register(.story) { [weak self] delta in
            self?.state.voiceTimer?.drain()
            self?.ambientTalk.tickAmbientSpeech()
            self?.runScenes(delta: delta)
            self?.socialActs.tick()
            self?.events.checkPlayerLocation()
        }
    }
}

extension StoryQuestStarts {
    /// The story half of the Papyrus bridge's natives; the scope fills them as it builds
    /// the bridge.
    func fillStoryNatives(
        _ story: inout PapyrusStoryNatives, _ session: inout PapyrusSessionNatives
    ) {
        story.questStarted = { [weak self] quest in
            self?.scenes.questDidStart(quest)
        }
        story.questFailed = { [weak self] quest in
            self?.questFailed(quest)
        }
        story.favorStateChanged = { [weak game = self.game] actor, isSet in
            game?.followerCommandWorld.favorStateChanged(actor, isDoingFavor: isSet)
        }
        session.conditionEvaluator = { [weak self] in
            ConditionEvaluator(
                context: self?.game.dialogueWorld.conditionContext()
                    ?? ConditionContext(functions: .standard)
            )
        }
    }
}
