// The model files behind the art that `Spell.Preload` asks for
// (docs/skyrim/scripting/papyrus-spell-natives.md#preload).

import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyRendering
import OpenSkySessionInterface

struct SpellArtPreload {
    let game: any MagicWorldHost
    let hazardHost: any MagicHazardHost

    func preloadArt(of spell: ReferenceKey) {
        guard let record = game.magic.caster?.spellbookAccess.record(spell) else { return }
        let paths = SpellPreloadArt(of: record).links.compactMap(preloadedModel)
        hazardHost.effectsWorld.effects.preloadModels(paths, for: spell)
    }

    func unloadArt(of spell: ReferenceKey) {
        hazardHost.effectsWorld.effects.releaseModels(for: spell)
    }

    private func preloadedModel(_ link: SpellPreloadArt.Link) -> String? {
        let records = hazardHost.effectsWorld.effects.records
        let items = game.combat.items
        guard let key = records.resolve(link.id, fromPlugin: link.plugin) else { return nil }
        switch link.kind {
        case .effect:
            return records.visualEffectSpec(key)?.artModel
        case .explosion:
            return records.explosions.record(key)?.record.model?.path
        case .projectile:
            return records.loadOrderFormID(key).flatMap { items?.projectileProfile($0) }?
                .visuals.model
        case .item:
            return records.loadOrderFormID(key).flatMap { items?.weapon($0) }?.fields.modelPath
        }
    }
}
