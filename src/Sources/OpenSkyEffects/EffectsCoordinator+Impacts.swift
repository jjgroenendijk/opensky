// What an impact leaves behind: its IPCT model at the contact point and its decal
// on the struck surface. Footsteps, melee hits, and projectile hits come here
// after their sound. See docs/skyrim/rendering/decals.md.

import Foundation
public import OpenSkyAudio
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyShaderTypes
public import OpenSkyWorldInterface
public import simd

/// The particle systems one live effect owns, and where they were placed.
struct EffectParticles {
    let playbacks: [ParticlePlayback]
    let addOns: [AddOnParticles]
    var placement: float4x4
    /// False while the model was not loaded when the playbacks were built, so the next
    /// frame builds them again.
    var settled: Bool

    /// Its own systems, then those born at its add-on nodes.
    var all: [ParticlePlayback] {
        playbacks + addOns.flatMap(\.playbacks)
    }
}

extension EffectsCoordinator {
    /// Shows `impact`'s model at `position`, and places `decal` on `surface`.
    public func showImpact(
        _ impact: Impact,
        decal: ImpactDecal?,
        at position: SIMD3<Float>,
        on surface: ImpactSurface
    ) {
        impactCount += 1
        lastImpact = (impact, decal)
        let normal = surfaceNormal(surface)
        if impactModelsEnabled, decal?.isAlone != true, let path = impact.modelPath {
            let axis = impact.modelAxis(normal: normal, travel: decal?.direction)
            visualEffects.attach(
                VisualEffectSpec(name: path, artModel: path, membrane: nil),
                to: axis.map { .surface(position, normal: $0) } ?? .point(position),
                cause: .impact,
                duration: impact.modelSeconds ?? Self.instantArtDuration
            )
        }
        guard decal?.isLeftOut != true, let look = decal?.look else { return }
        if
            case let .actor(key) = surface, skinDecals.decals.enabled,
            let frame = world?.effectTransform(of: key)
        {
            skinDecals.place(
                look, on: key, at: position, ownerTransform: frame,
                bones: world?.effectBones(of: key) ?? [:], forced: decal?.isForced == true
            )
            return
        }
        let placed = decals.place(
            look, at: decalPosition(position, on: surface), normal: normal,
            square: decal?.direction != nil, angle: decal?.angleThreshold, viewer: playerPosition
        )
        if let placed {
            decalsChanged = true
            if let layer = decal?.layerLook {
                decals.layer(layer, over: placed)
            }
        }
    }

    /// Past `fGunParticleCameraDistance` over `limitDivisor` from the camera, a projectile
    /// leaves no decal and makes no sound.
    public func showsProjectileMark(at position: SIMD3<Float>, limitDivisor: Float) -> Bool {
        guard let distance = cameraDistance(to: position) else { return true }
        return distance <= bloodSettings.projectileMarkDistance / limitDivisor
    }

    public func cameraDistance(to position: SIMD3<Float>) -> Float? {
        (world?.effectCamera?.eye).map { simd_distance($0, position) }
    }

    /// `decal` alone on a world surface, as blood sprayed around a hit leaves it. Blood
    /// reaches the blood depth, and its placement radius is the spacing divisor.
    @discardableResult
    public func placeImpactDecal(
        _ decal: ImpactDecal, at position: SIMD3<Float>, normal: SIMD3<Float>
    ) -> Bool {
        guard var look = decal.look else { return false }
        look.depth = Self.bloodDecalDepth
        guard
            decals.place(
                look, at: position, normal: surfaceNormal(.surface(normal: normal)),
                angle: decal.angleThreshold, viewer: playerPosition,
                spacing: decal.placementRadius
            ) != nil
        else { return false }
        decalsChanged = true
        return true
    }

    /// The last impact at the player's feet, on the ground. False before the first one.
    @discardableResult
    func repeatLastImpact() -> Bool {
        guard let last = lastImpact, let feet = world?.effectTransform(of: .player)?.columns.3
        else { return false }
        showImpact(last.impact, decal: last.decal, at: SIMD3(feet.x, feet.y, feet.z), on: .ground)
        return true
    }

    public var decalsEnabled: Bool {
        get { decals.enabled }
        set {
            decals.enabled = newValue
            if !newValue {
                clearDecals()
            }
        }
    }

    public var decalLimit: Int {
        get { decals.limit }
        set {
            decals.limit = max(newValue, 0)
            decalsChanged = true
        }
    }

    func clearDecals() {
        decals.removeAll()
        skinDecals.removeAll()
        decalsChanged = true
    }

    /// The game's `uMaxSkinDecalPerActor`.
    public var skinDecalsPerActor: Int {
        get { skinDecals.perActorLimit }
        set { skinDecals.perActorLimit = newValue }
    }

    /// The game's `bSkinnedDecals`; off clears the marks on actors.
    public var skinDecalsEnabled: Bool {
        get { skinDecals.decals.enabled }
        set {
            skinDecals.decals.enabled = newValue
            if !newValue {
                skinDecals.removeAll()
                decalsChanged = true
            }
        }
    }

    private func surfaceNormal(_ surface: ImpactSurface) -> SIMD3<Float> {
        guard case let .surface(normal) = surface, simd_length_squared(normal) > 1e-8 else {
            return SIMD3(0, 0, 1)
        }
        return simd_normalize(normal)
    }

    private func decalPosition(
        _ position: SIMD3<Float>,
        on surface: ImpactSurface
    ) -> SIMD3<Float> {
        guard
            case let .actor(key) = surface,
            let feet = world?.effectTransform(of: key)?.columns.3
        else { return position }
        return SIMD3(position.x, position.y, feet.z)
    }

    /// A model's up turned to `normal`, at `position`.
    static func surfaceTransform(_ position: SIMD3<Float>, normal: SIMD3<Float>) -> float4x4 {
        let up = simd_length_squared(normal) > 1e-8 ? simd_normalize(normal) : SIMD3(0, 0, 1)
        let (tangent, bitangent) = DecalRuntime.basis(around: up, angle: 0)
        return float4x4(columns: (
            SIMD4(tangent, 0), SIMD4(bitangent, 0), SIMD4(up, 0), SIMD4(position, 1)
        ))
    }

    /// Hands the renderer the decals, one batch per texture, after a change.
    /// Skin decals move with their actors, so a frame with any rebuilds the batches.
    func syncDecals(renderer: Renderer) throws {
        let onActors = skinDecals.worldDecals { [world] key in world?.skinDecalFrames(of: key) }
        guard decalsChanged || !onActors.isEmpty, let meshes else { return }
        decalsChanged = !onActors.isEmpty
        let placed = decals.decals.map { ($0, false) } + onActors.map { ($0, true) }
        try renderer.setDecals(EffectDecalBatches.batches(
            placed, textures: meshes.textures, angleCosine: decals.angleCosine
        ))
    }
}

nonisolated extension Impact {
    /// Nil when the impact shows no model.
    var modelPath: String? {
        model.map(\.path).flatMap { $0.isEmpty ? nil : $0 }
    }

    /// The axis the model's up turns to: 1 against the projectile's travel, 2 the travel
    /// mirrored about the surface, any other value the surface normal. Without the travel,
    /// 1 and 2 stand upright (docs/skyrim/formats/footstep.md).
    func modelAxis(normal: SIMD3<Float>, travel: SIMD3<Float>?) -> SIMD3<Float>? {
        let unit = travel.flatMap { simd_length_squared($0) > 1e-8 ? simd_normalize($0) : nil }
        switch effect?.orientation {
        case 1: return unit.map { -$0 }
        case 2: return unit.map { $0 - 2 * simd_dot($0, normal) * normal }
        default: return normal
        }
    }

    /// The `DATA` effect duration: the impact model's lifetime. Nil for 0.
    var modelSeconds: Float? {
        effect.flatMap { $0.duration > 0 && $0.duration.isFinite ? $0.duration : nil }
    }
}

nonisolated extension ImpactDecal {
    /// The `ENAM` layer's look: this decal's data with the second texture set.
    var layerLook: DecalLook? {
        guard let layer else { return nil }
        var second = ImpactDecal(
            diffusePath: layer.diffusePath, decal: decal, normalPath: layer.normalPath
        )
        second.specularShininess = specularShininess
        return second.look
    }

    /// Nil without a texture or a positive size.
    var look: DecalLook? {
        NIFShaderTextureSet.vfsKey(for: diffusePath).flatMap {
            var look = DecalLook(
                texture: $0, decal: decal, isLit: normalPath.map { !$0.isEmpty } ?? false
            )
            look?.specular = specularShininess ?? 0
            look?.heightTexture = heightPath.flatMap(NIFShaderTextureSet.vfsKey(for:))
            return look
        }
    }
}

extension EffectsCoordinator {
    /// The player's feet, which the game measures the decal distance from.
    var playerPosition: SIMD3<Float>? {
        world?.effectTransform(of: .player).map {
            SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z)
        }
    }
}
