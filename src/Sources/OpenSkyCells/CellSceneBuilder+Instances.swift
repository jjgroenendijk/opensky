// The model and behaviour each placed reference draws with, sorted for instancing.

import Foundation
import Metal
import OpenSkyActorPresentation
import OpenSkyBehavior
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyObjectAnimation
import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyTerrain
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

nonisolated extension CellSceneBuilder.CellInstanceResolver {
    /// Decodes the meshes of the placed models in parallel before the serial build.
    nonisolated private func predecodeModels(
        of refs: [PlacedReference]
    ) {
        let statIndex = owner.modelIndex.statIndexBuildingIfNeeded()
        let modelBaseIndex = owner.modelIndex.modelBaseIndexBuildingIfNeeded()
        owner.meshes.predecode(paths: refs.lazy.compactMap { ref -> String? in
            let resolved = owner.modelIndex.resolveBase(
                formID: ref.base.rawValue, statIndex: statIndex, modelBaseIndex: modelBaseIndex
            )
            return resolved?.isEditorMarker == false
                ? ref.modelOverride ?? resolved?.modelPath : nil
        })
    }

    /// Skips unknown bases, markers, and failed meshes. Sorted by
    /// (mesh path, FormID) so shared models sit together for instancing.
    nonisolated public func resolveInstances(
        refs: [PlacedReference],
        cellOwner: FormID? = nil,
        counts: inout BuildCounts
    ) -> [ResolvedInstance] {
        guard !refs.isEmpty else { return [] }
        counts.complexSceneObjects += complexSceneObjects(in: refs)
        let statIndex = owner.modelIndex.statIndexBuildingIfNeeded()
        let modelBaseIndex = owner.modelIndex.modelBaseIndexBuildingIfNeeded()
        predecodeModels(of: refs)
        defer { owner.meshes.dropPredecoded() }
        let doors = owner.objectBuilder.animated.sequenceDoors(in: refs)
        var instances: [ResolvedInstance] = []
        for ref in refs {
            let id = ref.formID.description
            guard
                let resolved = owner.modelIndex.resolveBase(
                    formID: ref.base.rawValue, statIndex: statIndex, modelBaseIndex: modelBaseIndex
                )
            else {
                Self.skipUnsupported(ref, counts: &counts)
                continue
            }
            guard
                let modelPath = ref.modelOverride
                ?? WorldModelPick(owner: owner).path(of: resolved, holder: ref.owner ?? cellOwner),
                !resolved.isEditorMarker
            else {
                counts.markers += 1
                let base = resolved.formID.description
                let type = resolved.recordType.description
                CellSceneBuilder.logger.info(
                    """
                    REFR \(id, privacy: .public): marker \(type, privacy: .public) \
                    \(base, privacy: .public), skipped
                    """
                )
                continue
            }
            var surface = owner.objectBuilder.surface(for: resolved)
                .withAlphaCutoff(ref.details.alpha?.x)
            surface.lightIsOff = ref.lightIsOff && resolved.recordType == "LIGH"
            surface.ammunition = ref.ammunitionLook(baseType: resolved.recordType)
            if
                var instance = loadInstance(
                    ref: ref, model: (modelPath, surface),
                    behavior: owner.objectBuilder.animated.objectBehavior(
                        recordType: resolved.recordType, modelPath: modelPath
                    ),
                    counts: &counts
                )
            {
                Self.setDoor(doors[ref.formID], on: &instance)
                instance.treeMotion = resolved.treeData.map(TreeMotion.init)
                instance.fadeCategory = resolved.fadeCategory(of: ref)
                instance.treeMotion?.ignoresFadeOptions =
                    instance.fadeCategory == .visibleWhenDistant
                instances.append(instance)
            }
            if modelBaseIndex[ref.base.rawValue]?.showsRainRipples == true {
                instances += rainRipple(over: ref, counts: &counts).map { [$0] } ?? []
            }
        }
        return instances.sorted { ($0.sortKey, $0.formID) < ($1.sortKey, $1.formID) }
    }

    nonisolated private static func skipUnsupported(
        _ ref: PlacedReference, counts: inout BuildCounts
    ) {
        counts.unsupportedBases += 1
        let id = ref.formID.description
        let base = ref.base.description
        CellSceneBuilder.logger.info(
            """
            REFR \(id, privacy: .public): base \(base, privacy: .public) \
            type not supported, skipped
            """
        )
    }

    nonisolated private static func setDoor(
        _ door: CellSceneBuilder.CellAnimatedObjectBuilder.SequenceDoorBase?,
        on instance: inout ResolvedInstance
    ) {
        instance.isSequenceDoor = door != nil
        instance.sequenceDoorKind = door?.kind ?? .door
    }

    /// The rain ripple mesh, 5 units above the water activator `ref`, unturned and unscaled
    /// (docs/skyrim/rendering/water.md#rain-and-wading). Nil when the mesh fails to load.
    nonisolated private func rainRipple(
        over ref: PlacedReference, counts: inout BuildCounts
    ) -> ResolvedInstance? {
        let surface = ModelSurfaceOverride(diffuseTexture: nil, normalTexture: nil, tint: nil)
        guard let model = attempt({ try owner.meshes.model(path: Self.rainRippleModel) }) else {
            counts.modelFailures += 1
            return nil
        }
        var ripple = ResolvedInstance(
            sortKey: Self.rainRippleModel, formID: ref.formID.rawValue,
            modelPath: Self.rainRippleModel, model: model, surface: surface,
            transform: MatrixMath.placement(
                position: ref.placement.position + SIMD3(0, 0, Self.rainRippleHeight),
                rotation: .zero, scale: 1
            )
        )
        ripple.isRainRipple = true
        return ripple
    }

    nonisolated static let rainRippleModel = #"meshes\water\defaultwaterripples.nif"#
    nonisolated static let rainRippleHeight: Float = 5

    /// Nil when the mesh fails to load or holds only editor-marker geometry.
    nonisolated private func loadInstance(
        ref: PlacedReference,
        model: (path: String, surface: ModelSurfaceOverride),
        behavior: BehaviorProjectAsset?,
        counts: inout BuildCounts
    ) -> ResolvedInstance? {
        let (modelPath, surface) = model
        do {
            let animated = behavior.flatMap { asset in
                attempt {
                    try owner.meshes.animatedObjectModel(
                        path: modelPath,
                        bones: Set(
                            owner.objectBuilder.animated.objectPoseRig(
                                modelPath: modelPath,
                                asset: asset
                            )?
                                .skeleton
                                .boneNames ?? asset.skeleton.boneNames
                        ),
                        reference: ref.formID.rawValue,
                        surface: surface
                    )
                }
            }
            let isSkyStatic = owner.interiorLighting.isSkyStatic(ref.base)
            var resolved = try ResolvedInstance(
                sortKey: attempt { try VirtualFileSystem.normalize(modelPath) } ?? modelPath,
                formID: ref.formID.rawValue,
                modelPath: modelPath,
                model: animated ?? owner.meshes.model(
                    path: modelPath, surface: surface, damageStage: ref.damageStage
                ),
                surface: surface,
                transform: MatrixMath.placement(
                    position: ref.placement.position,
                    rotation: ref.placement.rotation,
                    scale: ref.scale
                ),
                animated: animated == nil ? nil : behavior,
                emittance: owner.interiorLighting.emittanceSource(of: ref)
                    ?? (isSkyStatic ? .region(RegionEmittance.skyStaticsKey) : nil)
            )
            resolved.isSkyStatic = isSkyStatic
            resolved.boundMarker = ref.details.links["XMBR"]?.rawValue ?? 0
            return resolved
        } catch MeshLibraryError.editorMarkerOnly {
            counts.markers += 1
        } catch {
            counts.modelFailures += 1
            let id = ref.formID.description
            let reason = String(describing: error)
            CellSceneBuilder.logger.warning(
                """
                REFR \(id, privacy: .public): model \(modelPath, privacy: .public) \
                failed (\(reason, privacy: .public)), skipped
                """
            )
        }
        return nil
    }

    /// An armour piece shows `MOD4` when its owner is a female NPC, else `MOD2`. A faction
    /// owner gives `MOD2`, and an empty `MOD4` falls back to it (docs/skyrim/formats/armor.md).
    nonisolated struct WorldModelPick {
        let owner: CellSceneBuilder

        func path(of base: ResolvedBase, holder: FormID?) -> String? {
            guard
                let female = base.femaleModelPath, let holder,
                let found = owner.recordIndex.loadOrderIndexBuildingIfNeeded()
                    .record(withFormID: holder),
                found.record.type == "NPC_",
                let npc = attempt({
                    try ActorBase(record: found.record, localized: owner.file.isLocalized)
                }),
                npc.isFemale
            else { return base.modelPath }
            return female
        }
    }
}
