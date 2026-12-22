// The Papyrus natives `ScriptReferenceBindingsAdapter` fills as the bridge is built.

import Foundation
import MetalKit
import OpenSkyActorPresentation
import OpenSkyAgentControl
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyEffects
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyRuntimeState
import OpenSkyScripting
public import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

extension ScriptReferenceBindingsAdapter {
    /// Fills these natives as the bridge is built.
    public func fillReferenceRules(_ hooks: inout PapyrusGameNatives) {
        fillActivation(&hooks)
        hooks.clearExtraArrows = { [weak game = self.game] actor in
            guard let game, let host = game.streamer.referenceEntry(key: actor)?.formID else {
                return 0
            }
            return game.combat.removeArrows(stuckIn: host)
        }
        hooks.playImpact = { dataSet, pick in
            guard
                let id = self.game.scripts.bridge?.localFormID(of: dataSet),
                let hit = self.impactHit(of: pick),
                var impact = self.game.combatWorld.impact(dataSet: id, material: hit.material)
            else { return false }
            impact.surfaceNormal = hit.normal
            impact.direction = pick.direction
            self.game.combatWorld.playImpact(impact, at: hit.position)
            return true
        }
        hooks.resetCell = { [weak game = self.game] cell in
            guard
                let game, let reset = game.gameSession?.cellReset,
                let id = game.scripts.bridge?.localFormID(of: cell),
                let location = game.streamer.placedRecords?.location(ofCell: id)
            else { return false }
            reset.flagForReset(location)
            return true
        }
    }

    private func fillActivation(_ hooks: inout PapyrusGameNatives) {
        hooks.playerActivate = { [weak game = self.game] key, defaultOnly in
            guard
                let game, let reference = game.streamer.referenceEntry(key: key)?.formID,
                let interaction = game.streamer.residentInteraction(reference: reference)
            else { return nil }
            let target = InteractionTarget(
                interaction: interaction, hitPosition: interaction.position, distance: 0
            )
            return game.streamer.scriptActivate(target, defaultProcessingOnly: defaultOnly)
        }
        hooks.activationKind = { [weak game = self.game] key in
            guard let game, let entry = game.streamer.referenceEntry(key: key) else { return nil }
            return Self.activationKind(of: entry, records: game.streamer.placedRecords)
        }
        hooks.isNameless = { [weak game = self.game] key in
            guard
                let streamer = game?.streamer,
                let base = streamer.referenceEntry(key: key)?.placedReference?.base
            else { return false }
            return streamer.placedRecords?.activationBase(base)?.refusesUseWithoutName == true
        }
    }

    static func activationKind(
        of entry: RuntimeReferenceEntry, records: PlacedRecordLookup?
    ) -> PapyrusActivationKind {
        guard
            let reference = entry.placedReference,
            let type = records?.recordType(ofBase: reference.base)
        else { return .other }
        switch type {
        case "DOOR":
            return reference.teleportDestination == nil ? .ordinaryDoor : .loadDoor
        case "CONT":
            return .container
        case "FURN":
            return .furniture
        case "LIGH":
            return records?.isCarriedLight(reference.base) == true ? .item : .fixedLight
        case "STAT", "IDLM":
            return .fixed
        default:
            return ModelBase.itemTypes.contains(type) ? .item : .other
        }
    }
}
