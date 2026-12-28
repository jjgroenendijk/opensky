// Effect models join the scene's draw lists; membranes re-draw their target's
// meshes after the alpha-tested pass. See docs/opensky/rendering/visual-effects.md.

public import Metal
import OpenSkyFormatsCore
public import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

extension Renderer {
    /// Replaces the effect models. Rings grow to fit, new allocations go resident,
    /// and the previous models retire once in-flight frames drain.
    public func setEffectPlacements(
        _ placements: [RenderPlacement], animations: [any RenderAnimation] = []
    ) throws {
        let next = RenderScene(instances: placements, animations: animations)
        try growRings(
            drawCount: scene.drawCount + rigDrawCount + next.drawCount,
            instanceCount: scene.instanceCount + rigInstanceCount + next.instanceCount
        )
        let retiring = effects.scene.residencyAllocations
        effects.scene = next
        let added = next.residencyAllocations
        if !added.isEmpty {
            residencySet.addAllocations(added)
            residencySet.commit()
        }
        retireAllocations(retiring)
    }

    /// Replaces the membranes and grows the rings for the draws they repeat. `textures`
    /// holds the fill and palette textures by their `textures\` path.
    public func setMembranes(
        _ membranes: [MembraneDraw], textures: [String: any MTLTexture] = [:]
    ) throws {
        effects.membranes = membranes
        effects.holes = MembraneHolesFrame(membranes: membranes)
        let old = Set(effects.membraneTextures.values.map { ObjectIdentifier($0) })
        if Set(textures.values.map { ObjectIdentifier($0) }) != old {
            let retiring = effects.membraneTextures.values.map { $0 as any MTLAllocation }
            effects.membraneTextures = textures
            let added = textures.values.map { $0 as any MTLAllocation }
            if !added.isEmpty {
                residencySet.addAllocations(added)
                residencySet.commit()
            }
            retireAllocations(retiring)
        }
        guard !membranes.isEmpty else { return }
        let groups = membranes.prefix(EffectLayer.membraneLimit)
            .flatMap { membraneGroups(for: $0) }
        try growRings(
            drawCount: scene.drawCount + rigDrawCount + effects.scene.drawCount + groups.count,
            instanceCount: scene.instanceCount + rigInstanceCount + effects.scene.instanceCount
                + groups.reduce(0) { $0 + $1.instances.count }
        )
    }

    /// Draws and instances the player rigs, the loading cover, the effect particle
    /// systems, and the world map's clouds add on top of the scene.
    var rigDrawCount: Int {
        (frameInput.rigs.body?.render.drawCount ?? 0)
            + (frameInput.rigs.arms?.render.drawCount ?? 0)
            + (effects.bookModel.rig?.render.drawCount ?? 0)
            + (effects.loadingCover?.drawCount ?? 0) + effects.particles.count
            + (effects.loadingCover?.particles.count ?? 0)
            + (worldMapClouds?.scene?.drawCount ?? 0)
    }

    var rigInstanceCount: Int {
        (frameInput.rigs.body?.render.instanceCount ?? 0)
            + (frameInput.rigs.arms?.render.instanceCount ?? 0)
            + (effects.bookModel.rig?.render.instanceCount ?? 0)
            + (effects.loadingCover?.instanceCount ?? 0)
            + (worldMapClouds?.scene?.instanceCount ?? 0)
    }

    /// Encodes every membrane over the meshes of its target. Skipped in a debug view,
    /// which replaces the shaded surface. A membrane that would overflow the rings waits.
    func encodeMembranes(state: inout ScenePassState) {
        effects.lastMembraneDraws = 0
        guard !effects.membranes.isEmpty, !isRenderDebugActive else { return }
        state.encoder.setDepthStencilState(effects.depthState)
        state.encoder.setDepthBias(-1, slopeScale: -1, clamp: 0)
        state.refractedActors = .covers
        defer { state.refractedActors = .leavesOut }
        for (index, membrane) in effects.membranes.prefix(EffectLayer.membraneLimit).enumerated() {
            let groups = membraneGroups(for: membrane)
            let instances = groups.reduce(0) { $0 + $1.instances.count }
            guard
                !groups.isEmpty,
                state.drawCursor + groups.count <= drawUniformSlotCapacity,
                state.instanceCursor + instances <= instanceSlotCapacity
            else { continue }
            var uniforms = MembraneUniforms(
                fill: SIMD4(membrane.fill, membrane.fillAlpha),
                edge: SIMD4(membrane.edge, membrane.edgeFalloff),
                uv: SIMD4(lowHalf: membrane.uvScale, highHalf: membrane.uvOffset),
                params: SIMD4(
                    membrane.edgeAlpha, membrane.alphaReference, membrane.paletteRow,
                    membrane.colorScale
                ),
                flags: membrane.shaderFlags
            )
            let textures = effects.membraneTextures
            let fallback = swf.whiteTexture
            argumentTable.setTexture(
                (membrane.fillTexture.flatMap { textures[$0] } ?? fallback).gpuResourceID,
                index: TextureIndex.membraneFill.rawValue
            )
            argumentTable.setTexture(
                (membrane.paletteTexture.flatMap { textures[$0] } ?? fallback).gpuResourceID,
                index: TextureIndex.membranePalette.rawValue
            )
            let offset = EffectLayer.uniformStride
                * (state.slot * EffectLayer.membraneLimit + index)
            unsafe effects.uniformBuffer.contents().advanced(by: offset)
                .copyMemory(from: &uniforms, byteCount: MemoryLayout<MembraneUniforms>.size)
            argumentTable.setAddress(
                effects.uniformBuffer.gpuAddress + UInt64(offset),
                index: BufferIndex.membraneUniforms.rawValue
            )
            // The game shows the blood shape at a blood fade of 0 to carry the membrane.
            state.weaponBloodAlpha = membrane.bloodGeometry ? 0 : nil
            encode(
                groups: groups,
                pipelines: GroupPipelines(
                    staticMesh: effects.staticPipeline, skinned: effects.skinnedPipeline,
                    morphedSkinned: effects.morphedPipeline
                ),
                state: &state
            )
            state.weaponBloodAlpha = nil
            effects.lastMembraneDraws += 1
        }
        state.encoder.setDepthBias(0, slopeScale: 0, clamp: 0)
        state.encoder.setDepthStencilState(depthState)
    }

    /// The groups one membrane covers: its target's, only their skin with flag 0x20, or a
    /// weapon's first blood or decal shape with the blood geometry flag.
    func membraneGroups(for membrane: MembraneDraw) -> [DrawGroup] {
        let groups = membraneGroups(for: membrane.target)
        if membrane.bloodGeometry, membrane.target.isWeapon {
            return DrawGroup.bloodGeometry(of: groups)
        }
        guard membrane.skinOnly else { return groups }
        let skin = UInt32(ShadingTerm.faceDetail.rawValue | ShadingTerm.faceTint.rawValue)
            | UInt32(ShadingTerm.skinTint.rawValue)
        return groups.filter { $0.material.surface.flags & skin != 0 }
    }

    /// The draw groups of one target, cut down to its own instances.
    func membraneGroups(for target: MembraneTarget) -> [DrawGroup] {
        switch target {
        case .player:
            guard let body = frameInput.rigs.body, isPlayerBodyVisible else { return [] }
            return body.render.opaque + body.render.alphaTested
        case let .actor(owner):
            return actorGroupsByOwner[owner] ?? []
        case .playerWeapon:
            let body = isPlayerBodyVisible ? frameInput.rigs.body?.render : nil
            return DrawGroup.heldWeapons(
                in: [frameInput.rigs.arms?.render, body].compactMap(\.self)
                    .flatMap { $0.opaque + $0.alphaTested }
            )
        case let .actorWeapon(owner):
            return DrawGroup.heldWeapons(in: actorGroupsByOwner[owner] ?? [])
        case let .playerHandWeapon(offHand):
            return DrawGroup.heldWeapons(in: membraneGroups(for: .playerWeapon), offHand: offHand)
        case let .actorHandWeapon(owner, offHand):
            return DrawGroup.heldWeapons(
                in: actorGroupsByOwner[owner] ?? [], offHand: offHand
            )
        }
    }
}

nonisolated extension DrawGroup {
    /// The groups cut down to their held-weapon instances, so a shield or a quiver stays bare.
    /// `offHand` keeps the weapon of one hand; nil keeps both.
    static func heldWeapons(in groups: [DrawGroup], offHand: Bool? = nil) -> [DrawGroup] {
        groups.compactMap { group in
            let weapons = group.instances.filter {
                $0.isHeldWeapon && (offHand == nil || $0.isOffHandWeapon == offHand)
            }
            guard !weapons.isEmpty else { return nil }
            return DrawGroup(
                mesh: group.mesh, material: group.material, faceMorph: group.faceMorph,
                instances: weapons
            )
        }
    }

    /// The first blood or decal shape of a weapon's groups depth first, or all of them when
    /// it has none (docs/skyrim/formats/effect-shaders.md).
    static func bloodGeometry(of groups: [DrawGroup]) -> [DrawGroup] {
        let marked = groups.filter { $0.isWeaponBlood || $0.material.drawState.decal }
        let first = marked.min {
            ($0.instances.map(\.shapeOrder).min() ?? 0) <
                ($1.instances.map(\.shapeOrder).min() ?? 0)
        }
        return first.map { [$0] } ?? groups
    }

    /// The scene's actor-layer groups split by instance owner, opaque before alpha-tested.
    static func actorGroupsByOwner(in scene: RenderScene) -> [UInt32: [DrawGroup]] {
        var byOwner: [UInt32: [DrawGroup]] = [:]
        for group in scene.opaque + scene.alphaTested where group.layer == .actors {
            var owners: [UInt32] = []
            var instancesByOwner: [UInt32: [DrawInstance]] = [:]
            for instance in group.instances {
                if instancesByOwner[instance.owner] == nil {
                    owners.append(instance.owner)
                }
                instancesByOwner[instance.owner, default: []].append(instance)
            }
            for owner in owners {
                byOwner[owner, default: []].append(DrawGroup(
                    mesh: group.mesh,
                    material: group.material,
                    faceMorph: group.faceMorph,
                    instances: instancesByOwner[owner] ?? []
                ))
            }
        }
        return byOwner
    }
}
