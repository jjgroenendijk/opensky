// Short lights and models: a projectile's muzzle flash and an explosion's light.
// See docs/skyrim/magic/spell-delivery.md#what-a-projectile-shows.

import Foundation
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyRendering
public import OpenSkyWorldInterface
public import simd

extension EffectsCoordinator {
    /// At most this many flash lights live; the oldest goes first. OpenSky's limit.
    public static let flashLightLimit = 8
    /// At most this many beams show; the oldest goes first. OpenSky's limit.
    public static let beamLimit = 16

    /// Shows one beam projectile (docs/skyrim/magic/lightning-beams.md).
    public func showBeam(_ beam: LightningBeam) {
        guard !beam.isGone else { return }
        beamCount += 1
        var shown = beam
        shown.id = beamCount
        beams.append(shown)
        if beams.count > Self.beamLimit {
            beams.removeFirst(beams.count - Self.beamLimit)
        }
    }

    /// Replaces the flames that show (docs/skyrim/magic/flame-spells.md#the-model).
    public func showFlames(_ flames: [LiveFlame]) {
        self.flames = flames
    }

    public func widestDeclinationVariation(ofModel path: String) -> Float? {
        meshes?.extraData.widestDeclinationVariation(forPath: path)
    }

    var flameModels: [VisualEffectModel] {
        flames.map {
            var model = VisualEffectModel(
                path: $0.model, transform: $0.transform, instanceID: $0.instanceID
            )
            model.addOns = .whenFlagged
            return model
        }
    }

    /// Each frame a beam sits at its casting node and turns with its caster's aim.
    func ageBeams(_ seconds: Float) {
        guard seconds > 0 else { return }
        for index in beams.indices {
            beams[index].elapsed += seconds
            let beam = beams[index]
            if let node = beam.node, let bone = world?.effectBones(of: beam.caster)[node] {
                beams[index].origin = SIMD3(bone.columns.3.x, bone.columns.3.y, bone.columns.3.z)
            }
            if let aim = world?.beamAim(of: beam.caster) {
                beams[index].direction = aim
            }
        }
        beams.removeAll(where: \.isGone)
    }

    public func addFlashLight(_ flash: FlashLight) {
        guard flash.duration.isFinite, flash.duration > 0 else { return }
        flashLights.append(flash)
        if flashLights.count > Self.flashLightLimit {
            flashLights.removeFirst(flashLights.count - Self.flashLightLimit)
        }
    }

    /// The `NAM1` model along the shot, and the muzzle light, for the flash's time.
    public func showMuzzleFlash(
        _ flash: MuzzleFlash, at position: SIMD3<Float>, along direction: SIMD3<Float>
    ) {
        if let model = flash.model {
            showModel(
                model, at: .facing(position, forward: direction), cause: .casting,
                look: (flash.duration, 1)
            )
        }
        if let key = flash.light {
            addFlashLight(FlashLight(light: key, position: position, duration: flash.duration))
        }
    }

    public func lightNodes(ofModel path: String) -> LightModelNodes? {
        meshes?.extraData.lightNodes(forPath: path)
    }

    public func lightNode(ofModel path: String, effect id: Int) -> float4x4? {
        lightNodes(ofModel: path)?.light(movedBy: drawing.nodeDeltas[id] ?? [:])
    }

    public func artLight(of magicEffect: ReferenceKey, on actor: ReferenceKey) -> SIMD3<Float>? {
        let art = visualEffects.instances.first {
            $0.magicEffect == magicEffect && $0.anchor == .actor(actor) && $0.spec.artModel != nil
        }
        guard
            let art, let model = art.spec.artModel,
            let node = lightNode(ofModel: model, effect: art.id),
            let place = Self.locate(art.anchor, world: world)
        else { return nil }
        let light = (place * node).columns.3
        return SIMD3(light.x, light.y, light.z)
    }

    func ageFlashLights(_ seconds: Float) {
        guard seconds > 0 else { return }
        for index in flashLights.indices {
            flashLights[index].elapsed += seconds
        }
        flashLights.removeAll { $0.elapsed >= $0.duration }
    }
}
