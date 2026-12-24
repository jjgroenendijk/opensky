// Damage of a hit, a blast, or a flame to a destructible object. NPCs notice what the player
// destroys (docs/skyrim/dialogue/player-comments.md#the-acts).

import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkySessionInterface

struct ObjectDamage {
    private let scripts: any ScriptPort
    private let story: any StoryWorldPort

    init(scripts: any ScriptPort, story: any StoryWorldPort) {
        self.scripts = scripts
        self.story = story
    }

    /// False when the object is not destructible.
    @discardableResult
    func deal(
        _ amount: Float, to object: ReferenceKey, by attacker: ReferenceKey?
    ) -> Bool {
        let wasWhole = attacker == .player && !isDestroyed(object)
        let isDestructible = scripts.bridge?
            .damageDestructible(object, amount: amount, forced: false) ?? false
        if wasWhole, isDestroyed(object) {
            story.notePlayerAct(.destroy, on: object)
        }
        return isDestructible
    }

    private func isDestroyed(_ object: ReferenceKey) -> Bool {
        scripts.bridge?.scriptedState(of: object).flag(ScriptedStateName.destroyed) == true
    }
}
