// Builds a resident actor's idle playback from its assembly, caching one clip per
// skeleton and sex on the builder.

import OpenSkyActorPresentation
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyRendering
import OpenSkyWorldInterface

nonisolated extension CellSceneBuilder.CellActorAnimationBuilder {
    /// `severedHead` marks the cut head of a decapitated actor, posed apart from its body.
    nonisolated func makeAnimationPlayback(
        assembly: ActorAssembly<ActorRenderAsset>,
        severedHead: Bool = false
    ) -> Result<ActorAnimationPlayback, ActorAnimationLoadError> {
        guard let skeletonPath = assembly.visual.skeletonPath else {
            return .failure(.unsupportedSkeleton("<missing>"))
        }
        guard let meshPath = attempt({ try VirtualFileSystem.meshPath(skeletonPath) }) else {
            return .failure(.unsupportedSkeleton(skeletonPath))
        }
        let key = ActorAnimationCacheKey(
            skeletonPath: meshPath,
            female: assembly.visual.appearance.isFemale.value
        )
        let clip: ActorAnimationClip
        if let cached = owner.caches.actorAnimationClips[key] {
            clip = cached
        } else {
            do {
                clip = try loadAnimationClip(key: key)
                owner.caches.actorAnimationClips[key] = clip
            } catch let error as ActorAnimationLoadError {
                return .failure(error)
            } catch {
                return .failure(.invalid(key.skeletonPath, error))
            }
        }
        let model = owner.caches.skeletonModel(
            meshPath: meshPath, rigBones: Set(clip.skeleton.boneNames), in: owner.fileSystem
        )
        return .success(ActorAnimationPlayback(
            actor: assembly.actor,
            clip: clip,
            models: assembly.models.map(\.asset.model),
            female: assembly.visual.appearance.isFemale.value,
            transform: assembly.transform,
            sheathNodes: assembly.visual.sheathNodes,
            armorAddons: assembly.visual.wornArmorAddons,
            weaponAdjust: assembly.visual.wornWeaponAdjust,
            attachments: assembly.visual.attachments,
            posesSeveredHead: severedHead,
            lagBones: model.lagBones,
            modelNodes: model.nodes,
            decapitationArmour: assembly.visual.decapitationArmour
        ))
    }

    nonisolated private func loadAnimationClip(
        key: ActorAnimationCacheKey
    ) throws -> ActorAnimationClip {
        try ActorAnimationClipLoader.clip(
            skeletonMeshPath: key.skeletonPath,
            animationPaths: ActorAnimationClipLoader.idleAnimationPaths(
                skeletonMeshPath: key.skeletonPath, female: key.female
            ),
            exists: { owner.fileSystem?.exists($0) ?? false },
            readHKX: readHKX
        )
    }

    nonisolated private func readHKX(path: String) throws -> HKXFile {
        guard
            let fileSystem = owner.fileSystem,
            let data = attempt({ try fileSystem.contents(forPath: path) })
        else {
            throw ActorAnimationLoadError.missing(path)
        }
        do {
            return try HKXFile(data: data)
        } catch {
            throw ActorAnimationLoadError.invalid(path, error)
        }
    }
}

/// What a skeleton mesh adds to its Havok rig.
nonisolated struct ActorSkeletonModel: Sendable {
    let lagBones: ActorLagBoneRig?
    let nodes: ActorModelNodes
}

nonisolated extension CellSceneCaches {
    /// The nodes of a skeleton mesh outside its rig, read once per skeleton.
    func skeletonModel(
        meshPath path: String, rigBones: Set<String>, in files: (any GameFileSource)?
    ) -> ActorSkeletonModel {
        if let known = actorSkeletonModels[path] {
            return known
        }
        let animation = files.flatMap { source in
            attempt {
                try NIFNodeAnimationDecoder.animation(
                    of: NIFFile(data: source.contents(forPath: path))
                )
            }
        }
        let model = ActorSkeletonModel(
            lagBones: animation.flatMap { ActorLagBoneRig(animation: $0, rigBones: rigBones) },
            nodes: animation.map { ActorModelNodes(animation: $0, rigBones: rigBones) } ?? .empty
        )
        actorSkeletonModels[path] = model
        return model
    }
}
