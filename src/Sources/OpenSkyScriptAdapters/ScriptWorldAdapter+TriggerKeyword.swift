// An activator with a `KNAM` keyword sends trigger enter and leave events only for an
// actor that has the keyword (docs/skyrim/formats/world-records.md).

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyScripting
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

extension ScriptWorldAdapter {
    /// Whether a trigger's `KNAM` keyword lets an actor's enter and leave events through.
    struct TriggerKeywords {
        let owner: ScriptWorldAdapter

        func sees(_ event: TriggerTransitionEvent) -> Bool {
            guard
                let keyword = owner.game.streamer.placedRecords?
                    .activatorKeyword(for: event.reference)
            else { return true }
            guard let bridge = owner.state.bridge else { return false }
            return actor(event.actor ?? bridge.playerKey, hasKeyword: keyword, bridge: bridge)
        }

        /// The actor's own keywords, its base's, and its race's all count.
        private func actor(
            _ actor: ReferenceKey,
            hasKeyword keyword: FormID,
            bridge: PapyrusWorldStateBridge
        ) -> Bool {
            guard let keywordKey = bridge.referenceKey(forFormID: keyword) else { return false }
            if bridge.formHasKeyword(actor, keyword: keywordKey) == true {
                return true
            }
            let hosts = owner.hosts
            guard
                let holder = hosts.actorWorld.actorValueHolder(for: actor),
                let race = hosts.actorValues.runtime?.baseline(of: holder).race,
                let raceKey = bridge.referenceKey(forFormID: race)
            else { return false }
            return bridge.formHasKeyword(raceKey, keyword: keywordKey) == true
        }
    }
}
