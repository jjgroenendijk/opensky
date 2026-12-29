// How the effect models reach the renderer: posed copies, plain placements, and the
// particle systems their meshes carry. Only the GPU tests reach it: each call hands its
// draws to the Metal renderer.

import Foundation
@preconcurrency @unsafe import Metal
import OpenSkyAudio
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyShaderTypes
import OpenSkyWorldInterface
import simd

/// The drawing part of `EffectsCoordinator`. It holds the mesh library and the particle
/// state, not the coordinator.
final class EffectModelDrawing {
    let meshes: MeshLibrary?
    private let addOns: SharedAddOnModels
    /// Poses effect models that run their own animation graph.
    weak var posing: (any EffectModelPosing)?
    private(set) var failedModels: Set<String> = []
    /// The particle systems of each live effect, by instance id.
    private var particles: [Int: EffectParticles] = [:]
    /// The shared particles of effects that ended, until the last one dies.
    private var orphans: [ParticlePlayback] = []
    private var drewModels = false
    /// The nodes each posed effect moved in the last frame, by instance id.
    private(set) var nodeDeltas: [Int: [String: float4x4]] = [:]
    /// `sParticleArrayAttachExcludeList` and the rest of the particle array settings.
    var arraySettings = ParticleArraySettings.vanilla

    init(meshes: MeshLibrary?, addOns: SharedAddOnModels) {
        self.meshes = meshes
        self.addOns = addOns
    }

    /// Hands the renderer this frame's models: the effects' own, posed where a graph runs
    /// them, then `models.extra`, the debris and projectile models other runtimes own, and the
    /// meshes of the mesh particle systems, the placed ones too.
    func draw(
        _ models: (effects: [VisualEffectModel], extra: [VisualEffectModel]),
        seconds: Float, renderer: Renderer
    ) throws {
        let posed = posing?.pose(models.effects, deltaTime: seconds) ?? [:]
        nodeDeltas = posed.mapValues(\.nodeDeltas)
        let all = models.effects + models.extra
        try syncParticles(all, posed: posed, renderer: renderer)
        let playbacks = particles.keys.sorted().flatMap { particles[$0]?.all ?? [] } + orphans
        let meshParticles = playbacks.flatMap { $0.meshPlacements() }
            + renderer.scene.meshParticlePlacements
        guard !all.isEmpty || !meshParticles.isEmpty || drewModels else { return }
        let placements = models.effects.compactMap { model -> RenderPlacement? in
            if let id = model.instanceID, let copy = posed[id] {
                return placement(model, drawing: copy.model)
            }
            return placement(model)
        } + models.extra.compactMap(placement) + meshParticles
        try renderer.setEffectPlacements(
            placements, animations: posed.keys.sorted().compactMap { posed[$0]?.animation }
        )
        drewModels = !all.isEmpty || !meshParticles.isEmpty
    }

    private static let plain = ModelSurfaceOverride(
        diffuseTexture: nil, normalTexture: nil, tint: nil
    )
    private static let withoutTrail = {
        var surface = plain
        surface.ammunition = .landed
        return surface
    }()

    private func placement(_ model: VisualEffectModel) -> RenderPlacement? {
        guard let meshes, !failedModels.contains(model.path) else { return nil }
        do {
            return try placement(model, drawing: meshes.model(
                path: model.path, surface: model.hidesTrail ? Self.withoutTrail : Self.plain
            ))
        } catch {
            failedModels.insert(model.path)
            return nil
        }
    }

    /// `drawn` is the shared mesh, or the effect's own posed copy.
    private func placement(
        _ model: VisualEffectModel, drawing drawn: RenderModel
    ) -> RenderPlacement {
        var placement = RenderPlacement(
            model: drawn, transform: model.transform, castsShadows: false, layer: .particles
        )
        placement.fadeOut = model.fadeOut
        placement.alphaFade = model.alphaFade
        placement.shapeStretch = meshes.map { stretch(of: model, meshes: $0) } ?? 1
        return placement
    }

    private func stretch(of model: VisualEffectModel, meshes: MeshLibrary) -> Float {
        model.beamLength.map { meshes.beamStretch(path: model.path, length: $0) } ?? 1
    }

    /// Hands each particle array that follows its target the target's nodes this frame.
    func feedArrays(
        _ models: [VisualEffectModel],
        targets: (EffectAnchor, ParticleArrayWalk) -> [ParticleArraySegment]
    ) {
        for model in models {
            guard
                let id = model.instanceID, let anchor = model.anchor,
                let playbacks = particles[id]?.playbacks.filter(\.followsTarget),
                !playbacks.isEmpty
            else { continue }
            let walk = ParticleArrayWalk(
                excluded: arraySettings.excludedNodes,
                emitterObjects: playbacks.flatMap(\.arrayEmitterObjects)
            )
            let segments = targets(anchor, walk)
            playbacks.forEach { $0.setArrayTargets(segments) }
        }
    }

    /// Where effect `id` stands, and the live particles of each of its particle systems.
    func particles(ofEffect id: Int) -> (origin: SIMD3<Float>, live: [(String, Int)])? {
        guard let effect = particles[id] else { return nil }
        let origin = effect.placement.columns.3
        return (
            SIMD3(origin.x, origin.y, origin.z),
            effect.all.map { ($0.name, $0.liveCount) }
        )
    }

    /// Starts the particle systems of new effects, moves the emitters of moving ones, and
    /// drops those of effects that ended.
    func syncParticles(
        _ models: [VisualEffectModel], posed: [Int: PosedEffectModel] = [:], renderer: Renderer
    ) throws {
        guard let meshes else { return }
        var live: [Int: EffectParticles] = [:]
        var changed = false
        for model in models {
            guard let id = model.instanceID else { continue }
            defer {
                let sequences = posing?.playedSequences(ofEffect: id) ?? []
                live[id]?.playbacks.forEach { $0.play(sequences) }
            }
            if var existing = particles[id], existing.settled {
                if let nodes = posed[id]?.nodeDeltas {
                    // A posed model's nodes move each frame, so its emitters follow them.
                    for playback in existing.playbacks {
                        playback.move(to: model.transform, nodeDeltas: nodes)
                    }
                    existing.addOns.forEach { $0.move(with: model.transform, nodeDeltas: nodes) }
                    existing.placement = model.transform
                } else if existing.placement != model.transform {
                    existing.playbacks.forEach { $0.move(to: model.transform) }
                    existing.addOns.forEach { $0.move(with: model.transform, nodeDeltas: [:]) }
                    existing.placement = model.transform
                }
                live[id] = existing
                continue
            }
            let known = meshes.knowsParticles(path: model.path)
            let playbacks = attempt {
                try meshes.particlePlaybacks(
                    path: model.path, placementTransform: model.transform, formID: UInt32(id),
                    stretch: stretch(of: model, meshes: meshes)
                )
            } ?? []
            let isSettled = known || !playbacks.isEmpty
            let started = EffectParticles(
                playbacks: playbacks,
                addOns: isSettled ? addOnParticles(of: model, id: id, meshes: meshes) : [],
                placement: model.transform, settled: isSettled
            )
            live[id] = started
            changed = changed || !started.all.isEmpty
        }
        changed = changed || particles.keys.contains { id in
            live[id] == nil && particles[id]?.all.isEmpty == false
        }
        let orphaned = orphans.count
        orphans.removeAll { $0.liveCount == 0 }
        changed = changed || orphans.count != orphaned
        orphans += Self.orphans(of: particles.filter { live[$0.key] == nil })
        particles = live
        if changed {
            try renderer.setEffectParticles(
                live.keys.sorted().flatMap { live[$0]?.all ?? [] } + orphans
            )
        }
    }

    /// The shared particles that fly on without the model that gave them their births.
    private static func orphans(of ended: [Int: EffectParticles]) -> [ParticlePlayback] {
        let playbacks = ended.keys.sorted()
            .flatMap { ended[$0]?.addOns.flatMap(\.playbacks) ?? [] }
            .filter { $0.liveCount > 0 }
        playbacks.forEach { $0.stopBirths() }
        return playbacks
    }
}

extension EffectModelDrawing {
    /// The shared particles born at the add-on nodes of `model`.
    private func addOnParticles(
        of model: VisualEffectModel, id: Int, meshes: MeshLibrary
    ) -> [AddOnParticles] {
        let extra = meshes.extraData
        switch model.addOns {
        case .never: return []
        case .whenFlagged where !extra.flagsAddOns(forPath: model.path): return []
        case .whenFlagged, .always: break
        }
        return extra.addOnNodes(forPath: model.path).enumerated().compactMap { index, node in
            guard let path = addOns.paths[node.index] else { return nil }
            let playbacks = attempt { () -> [ParticlePlayback] in
                _ = try meshes.model(path: path)
                return try meshes.particlePlaybacks(
                    path: path,
                    placementTransform: MountedParticles.place(
                        of: node, in: model.transform, nodeDeltas: [:]
                    ),
                    formID: UInt32(truncatingIfNeeded: id &* 64 &+ index),
                    masterGroup: node.index
                )
            } ?? []
            return playbacks.isEmpty ? nil : AddOnParticles(node: node, playbacks: playbacks)
        }
    }
}
