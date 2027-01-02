// Graphics settings that change while the game runs.

import OpenSkyEffects
public import OpenSkyGameData
import OpenSkyRendering
import OpenSkyWorld

extension GameRun {
    /// Lowers the work per frame, or gives it back. The saved settings stay as they are.
    public func relieve(_ relief: LoadRelief) {
        guard relief != loadRelief else { return }
        loadRelief = relief
        applyGraphicsSettings()
    }

    /// Takes over the settings the player has now.
    public func applyGraphicsSettings() {
        guard let gameSession else { return }
        let renderer = gameSession.renderer
        let budget = renderer.textureStreaming.budgetBytes
        let settings = loadRelief.settings(from: playerSettingsStore)
        gameSession.applyGraphicsSettings(settings)
        session?.effects.applyGraphicsSettings(settings)
        renderer.frameRateCap = loadRelief.frameRateCap(renderer.frameRateCap)
        // Automatic measures the free memory, which the loaded textures already use, so each
        // new reading would give a smaller budget.
        let choice = playerSettingsStore.value(.textureBudget)
        if choice == textureBudgetChoice {
            renderer.textureStreaming.budgetBytes = budget
        }
        textureBudgetChoice = choice
    }
}
