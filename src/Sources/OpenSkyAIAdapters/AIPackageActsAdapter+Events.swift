// What a package's own record does at its begin, end, and change events: an idle, a
// line, and the weapon flags (docs/formats/packages.md#events).

import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface

extension AIPackageActsAdapter {
    /// Only a loaded actor says the line or moves its weapon. Answers the event's idle,
    /// which the adapter that owns idles plays.
    func runRecordEvent(_ event: PackageScriptEvent) -> ResolvedFormID? {
        let actor = event.actor
        guard actor != .player, game.streamer.residentActorEntry(key: actor) != nil else {
            return nil
        }
        if let drawn = event.weaponChange, !isFighting(actor) {
            let name = drawn ? Self.drawWeaponEvent : Self.sheatheWeaponEvent
            _ = game.actorGraphWorld.graphs.raise(name, on: actor)
        }
        guard let action = event.action else { return nil }
        let resolver = game.aiRecords?.packageStore?.translation(of: event.package.formID)?.source
            ?? game.scripts.bridge?.formIDResolver
        if let subtype = action.topicSubtype {
            game.storyWorld.sayTopic(subtype, speaker: actor, lookAt: nil)
        } else if
            let topic = action.topic.flatMap({ resolver?.resolve($0) }),
            let local = game.dialogue.runtime?.dialogue.resolver.localFormID(of: topic)
        {
            game.storyWorld.say(topic: local, speaker: actor, speakAs: nil)
        }
        return action.idle.flatMap { resolver?.resolve($0) }
    }

    private func isFighting(_ actor: ReferenceKey) -> Bool {
        game.combat.loop?.phase(of: actor)?.isEngaged == true
    }
}
