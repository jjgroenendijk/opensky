// The player settings the effects follow: the game's decal and skin decal options
// and OpenSky's impact-model switch.

public import OpenSkyGameData
import OpenSkyRenderCore

extension EffectsCoordinator {
    public func applyGraphicsSettings(_ store: PlayerSettingsStore) {
        GraphicsSettings(owner: self).apply(store)
    }

    /// Reads the decal, blood, and impact options from the player settings.
    struct GraphicsSettings {
        unowned let owner: EffectsCoordinator

        func apply(_ store: PlayerSettingsStore) {
            owner.impactModelsEnabled = store.bool(.impactEffects)
            owner.screenBloodEnabled = store.bool(.screenBlood)
            owner.goreEnabled = store.bool(.gore)
            owner.healthCues.pulseEnabled = store.bool(.lowHealthPulse)
            owner.decalsEnabled = store.bool(.decals)
            let limit = store.value(.decalLimit)
            owner.decalLimit = limit.isFinite && limit > 0 ? Int(min(limit, 10000)) : DecalRuntime
                .defaultLimit
            let perFrame = store.value(.decalsPerFrame)
            owner.decals.perFrameLimit = perFrame.isFinite && perFrame > 0
                ? Int(min(perFrame, 10000)) : DecalRuntime.defaultPerFrameLimit
            owner.skinDecalsEnabled = store.bool(.decals) && store.bool(.skinDecals)
            let skinLimit = store.value(.skinDecalLimit)
            owner.skinDecals.decals.limit = skinLimit.isFinite && skinLimit > 0
                ? Int(min(skinLimit, 10000)) : SkinDecalRuntime.defaultLimit
            let skinPerFrame = store.value(.skinDecalsPerFrame)
            owner.skinDecals.decals.perFrameLimit = skinPerFrame.isFinite && skinPerFrame > 0
                ? Int(min(skinPerFrame, 10000)) : SkinDecalRuntime.defaultPerFrameLimit
        }
    }
}
