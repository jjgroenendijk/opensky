// Blood beyond the impact: the splatters on the screen when the player is hit, and the
// blood a weapon keeps
// (docs/opensky/rendering/visual-effects.md#blood).

import Metal
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRenderResources
import simd

extension EffectsCoordinator {
    /// The box depth of blood sprayed around a hit and of blood on the ground.
    nonisolated static let bloodDecalDepth: Float = 48

    public var screenBloodEnabled: Bool {
        get { screenBlood.enabled }
        set {
            screenBlood.enabled = newValue
            if !newValue {
                screenBlood.removeAll()
            }
        }
    }

    /// A hit of `damage` on the player. Returns how many splatters it placed.
    @discardableResult
    public func splatterScreen(damage: Float) -> Int {
        guard screenBlood.enabled else { return 0 }
        return screenBlood.splatter(damage: damage)
    }

    /// `count` splatters at once, for Papyrus `TriggerScreenBlood`.
    @discardableResult
    public func splatterScreen(count: Int) -> Int {
        guard screenBlood.enabled else { return 0 }
        return screenBlood.splatter(count: count)
    }

    /// Removes the blood on screen, for Papyrus `ClearTempEffects`.
    public func clearTemporaryBlood() {
        screenBlood.removeAll()
    }

    /// The weapon of `holder` hit a bleeding actor.
    public func bloodyWeapon(of holder: ReferenceKey) {
        let target: MembraneTarget? = holder == .player ? .playerWeapon
            : world?.membraneTarget(of: holder).flatMap { target in
                guard case let .actor(owner) = target else { return nil }
                return .actorWeapon(owner)
            }
        if let target {
            weaponBlood.bloody(target)
        }
    }

    /// The gore setting is off.
    public var hidesGore: Bool {
        !goreEnabled
    }

    /// Ages the blood and hands the renderer the splatters.
    func stepBlood(_ seconds: Float, renderer: Renderer) {
        screenBlood.advance(seconds)
        weaponBlood.advance(seconds)
        let draws = screenBlood.draws
        guard !draws.isEmpty || drewScreenBlood else { return }
        renderer.setScreenBlood(draws, textures: draws.isEmpty ? nil : loadScreenBloodTextures())
        drewScreenBlood = !draws.isEmpty
    }

    private func loadScreenBloodTextures() -> ScreenBloodTextures? {
        if let screenBloodTextures {
            return screenBloodTextures
        }
        guard let textures = meshes?.textures else { return nil }
        let loaded = ScreenBloodTextures.load(from: textures, settings: bloodSettings)
        screenBloodTextures = loaded
        return loaded
    }
}
