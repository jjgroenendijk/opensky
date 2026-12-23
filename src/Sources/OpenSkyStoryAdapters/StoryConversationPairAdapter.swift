// The two actors of a conversation scene: whether each is fit to talk, and their meeting,
// which the social pass runs (docs/skyrim/dialogue/conversation-scenes.md).

public import OpenSkyDialogue
import OpenSkyDialogueInterface
public import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `StoryConversationPairAdapter` reads from the session.
@MainActor
public protocol StoryConversationPairHost: AnyObject, SendableMetatype {
    var aiWorld: any AIWorldPort { get }
    var dialogue: any DialoguePort { get }
    var furniture: any FurniturePort { get }
    var magic: any MagicPort { get }
    var ragdoll: any RagdollPort { get }
    var storyManager: any StoryManagerPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `StoryWorldAdapter`, over its own narrow host.
public struct StoryConversationPairAdapter: SceneConversationPairs {
    public let game: any StoryConversationPairHost
    public let state: StoryPartState

    public func meet(_ first: ReferenceKey, _ second: ReferenceKey) -> Bool {
        game.storyManager.social.meetForScene(
            first: first, second: second, now: state.sceneSeconds
        )
    }

    /// Outdoors every pair is.
    public func areLevel(_ first: ReferenceKey, _ second: ReferenceKey) -> Bool {
        guard
            game.streamer.interiorScene != nil,
            let one = game.aiWorld.packageActorPosition(first),
            let other = game.aiWorld.packageActorPosition(second)
        else { return true }
        return abs(one.z - other.z) < SocialLimits.interiorHeight
    }

    public func isWalkRefused(_ first: ReferenceKey) -> Bool {
        game.storyManager.social.isWalkRefused(first: first)
    }

    public func ended(_ first: ReferenceKey, _ second: ReferenceKey) {
        game.storyManager.social.sceneEnded(first: first, second: second)
    }

    /// What keeps the actor from a talk with another NPC, besides its package.
    func fitness(of actor: ReferenceKey) -> SceneActorStatus {
        var status: SceneActorStatus = []
        if game.dialogue.dialogueMode.isTalking(actor) {
            status.insert(.countsDown)
        }
        if isHelpless(actor) {
            status.insert(.helpless)
        }
        if StorySocialSearchAdapter.posture(of: game.furniture.occupancies[actor]) == .sleeping {
            status.insert(.asleep)
        }
        return status
    }

    private func isHelpless(_ actor: ReferenceKey) -> Bool {
        game.ragdoll.knockdowns.isKnockedDown(actor)
            || game.magic.archetypeActions.influence(of: actor).isParalysed
            || game.worldState.component(ScriptedReferenceState.self, for: actor)?
            .flag(ScriptedStateName.unconscious) == true
    }
}
