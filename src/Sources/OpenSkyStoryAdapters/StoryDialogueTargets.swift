// Whom an actor speaks to, for `Actor.GetDialogueTarget`
// (docs/opensky/scripting/papyrus-world-reads.md).

import OpenSkyFormatsESM
import OpenSkyQuestsInterface
import OpenSkySessionInterface

extension StoryAmbientTalkAdapter {
    /// The player for the speaker of the player's conversation. Otherwise the actor it last
    /// spoke to, also between two lines, until its conversation ends.
    func dialogueTarget(of actor: ReferenceKey) -> ReferenceKey? {
        if game.dialogue.conversationSpeaker == actor {
            return .player
        }
        return isConversing(actor) ? state.addressed[actor]?.target : nil
    }

    /// Forgets the targets of conversations that ended, so that a later one starts with none.
    func dropEndedTargets() {
        state.addressed = state.addressed.filter { isConversing($0.key) }
    }

    /// A random conversation started: the first speaker gets its partner, before any line.
    func noteConversation(of speaker: ReferenceKey, with partner: ReferenceKey) {
        state.addressed[speaker] = (partner, state.sceneSeconds)
    }

    private func isConversing(_ actor: ReferenceKey) -> Bool {
        state.sceneSeconds < state.addressed[actor]?.until ?? 0
            || game.scenes.scene(holding: actor) != nil
            || game.storyManager.social.state.conversation(of: actor) != nil
    }
}
