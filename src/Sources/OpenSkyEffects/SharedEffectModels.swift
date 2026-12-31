// The effect models the game prepares three objects of. Impacts and splashes with one of these
// files share the three (docs/skyrim/physics/impulses.md#shared-splash-models).

import Foundation
public import OpenSkyGameData
public import OpenSkyRendering

nonisolated public enum SharedEffectModels {
    static let settings = [
        "sBloodParticleDefault", "sBloodParticleMeleeDefault", "sDismemberParticleDefault",
        "sDismemberRobotParticleDefault", "sSplashParticles", "sImpactParticleWoodDefault",
        "sImpactParticleMetalDefault"
    ]

    /// The files the settings name. The unmodded game names only the water splash.
    public static func resolve(
        store: GameSettingStore, text: GameTextResolver = { _ in nil }
    ) -> SharedModelLimit {
        var paths: [String] = []
        for name in settings {
            var path = name == "sSplashParticles" ? "Effects\\waterSplash.nif" : ""
            store.read(name, into: &path, \.self, text: text)
            paths.append(path)
        }
        return SharedModelLimit(paths: paths)
    }
}
