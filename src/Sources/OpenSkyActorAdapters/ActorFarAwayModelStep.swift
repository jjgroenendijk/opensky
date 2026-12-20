// Puts the far-away model on a far actor and takes it off a near one.
// Rules: docs/skyrim/formats/actors.md, the `NPC_` fields.

import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// Part of `ActorWorldAdapter`. It keeps each base's model, because the template chain
/// does not change while the game runs.
final class ActorFarAwayModelStep {
    let game: any ActorWorldHost
    var models: [FormID: FarAwayModel?] = [:]

    init(game: any ActorWorldHost) {
        self.game = game
    }

    /// Only a persistent actor in a worldspace switches, and never one the player rides.
    func advance(camera: SIMD3<Float>, actors: [CombatActorObservation]) {
        guard game.streamer.interiorScene == nil else { return }
        let ridden = game.mounts.drive?.mount
        for actor in actors where actor.key != .player && actor.key != ridden {
            guard
                let entry = game.streamer.referenceEntry(key: actor.key), entry.isPersistent,
                let base = entry.placedActor?.base, let model = model(of: base)
            else { continue }
            apply(model, to: actor.key, cameraDistance: simd_distance(camera, actor.feet))
        }
    }

    private func apply(_ model: FarAwayModel, to key: ReferenceKey, cameraDistance: Float) {
        let items = game.inventory.scriptItems
        let carried = items.scriptItemCount(model.armor, in: key) ?? 0
        let worn = items.scriptIsEquipped(model.armor, on: key) ?? false
        switch model.change(cameraDistance: cameraDistance, carried: carried, worn: worn) {
        case .show:
            _ = items.scriptEquipItem(model.armor, on: key, preventRemoval: false)
        case .hide:
            _ = items.scriptRemoveItem(model.armor, count: carried, from: key, to: nil)
        case nil:
            break
        }
    }

    private func model(of base: FormID) -> FarAwayModel? {
        if let known = models[base] {
            return known
        }
        let templates = game.actorRecords?.packageStore?.actorTemplates
        let model = templates.flatMap { resolver in
            attempt { try resolver.resolveFarAwayModel(base: base) }.flatMap(\.self)
        }
        models[base] = model
        return model
    }
}
