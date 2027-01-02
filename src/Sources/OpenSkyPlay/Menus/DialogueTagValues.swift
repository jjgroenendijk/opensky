// The two text tags the engine fills from the speaker.

import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsSWF
import OpenSkyGameData
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyPlayer
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

struct DialogueTagValues {
    let game: any DialogueMenuHost

    /// `<CrimeGold>`, the player's bounty with the speaker's crime faction, and
    /// `<BribeCost>`, the gold the speaker asks as a bribe, in whole gold.
    func values(_ speaker: ReferenceKey) -> [String: String] {
        guard let context = game.dialogue.runtime?.conditionContext(speaker: speaker)
        else { return [:] }
        var values: [String: String] = [:]
        if let gold = context.playerCrimeGold(owedTo: speaker) {
            values["CrimeGold"] = String(gold)
        }
        if
            let bribe = context[resolution: SpeechCheckResolution.self]
                .bribeAmount(of: speaker, actors: context.actors)
        {
            values["BribeCost"] = String(Int(max(bribe, 0)))
        }
        return values
    }
}
