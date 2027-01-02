import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyCells
public import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyCrimeInterface
import OpenSkyEffects
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

/// What `RagdollPoseReadsAdapter` reads from the session.
@MainActor
public protocol RagdollPoseReadsHost: AnyObject, SendableMetatype {
    func actorPlayback(for key: ReferenceKey) -> (any ActorAnimationPlaybackPort)?
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    func animatedPose(for key: ReferenceKey) -> [String: float4x4]?
    var gameSession: (any GameSessionPort)? { get }
    var renderer: (any RendererPort)? { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `RagdollWorldAdapter`, over its own narrow host.
public struct RagdollPoseReadsAdapter {
    public let game: any RagdollPoseReadsHost
}

extension RagdollPoseReadsAdapter {
    func displayName(of key: ReferenceKey, base: FormID) -> String {
        game.actorWorld.displayName(of: key, base: base) ?? ""
    }

    var ragdollResidents: [RagdollResident] {
        let streamer = game.streamer
        return streamer.residentActorEntries().compactMap { entry in
            entry.placedActor.map {
                RagdollResident(
                    key: entry.key,
                    position: streamer.npcTransform(for: entry.key)?.position
                        ?? $0.placement.position
                )
            }
        }
    }

    var residentRagdollCells: Set<CellSceneLocation> {
        game.streamer.residentCellLocations
    }

    public func hasZeroHealth(_ key: ReferenceKey) -> Bool {
        guard let values = game.actorValues.runtime, let holder = holder(of: key) else {
            return false
        }
        return values.hasZeroHealth(holder)
    }

    public func holder(of key: ReferenceKey) -> ActorValueHolder? {
        if key == .player {
            return .player
        }
        let streamer = game.streamer
        guard
            let actor = streamer.referenceEntry(key: key)?.placedActor
        else { return nil }
        return ActorValueHolder(
            key: key, subject: .actor(base: actor.base), cell: streamer.cellLocation(of: key)
        )
    }

    public func ragdollPose(of key: ReferenceKey) -> RagdollActorPose? {
        if key == .player {
            return playerRagdollPose
        }
        let streamer = game.streamer
        guard
            let renderer = game.renderer,
            let actor = streamer.referenceEntry(key: key)?.placedActor,
            let playback = game.actorPlayback(for: key),
            let animated = playback.orderedPose(at: renderer.animationTime)
        else { return nil }
        let frame = streamer.drawnFrame(of: key, placed: actor.placement, scale: actor.scale)
        return RagdollActorPose(
            reference: actor.formID,
            cell: streamer.cellLocation(of: key) ?? .interior(actor.formID),
            scale: frame.scale,
            actorToWorld: frame.actorToWorld,
            skeletonMeshPath: playback.clip.skeletonMeshPath,
            skeleton: playback.clip.skeleton,
            animatedBoneMatrices: animated,
            attachments: playback.attachments
        )
    }

    public func placedDeath(of key: ReferenceKey) -> PlacedDeath? {
        guard let actor = game.streamer.referenceEntry(key: key)?.placedActor else { return nil }
        let bones = actor.details.ragdollBones.map {
            RagdollStoredBone(part: $0.boneID, position: $0.position, rotation: $0.rotation)
        }
        let pose = bones.isEmpty ? nil : RagdollStoredPose(
            bones: bones, rootRotation: actor.details.ragdollBipedRotation
        )
        guard actor.startsDead || pose != nil else { return nil }
        return PlacedDeath(startsDead: actor.startsDead, pose: pose)
    }

    public func animatedPose(of key: ReferenceKey) -> [String: float4x4]? {
        if key == .player {
            return game.gameSession?.playerAnimation?.animatedBonesByName
        }
        return game.animatedPose(for: key)
    }

    /// The player body is drawn apart from the cell's actors, so its pose comes from
    /// the graph's buffer and its placement from the body.
    private var playerRagdollPose: RagdollActorPose? {
        guard
            let body = game.gameSession?.playerBody,
            let skeletonPath = body.assembly.visual.skeletonPath
                .flatMap({ path in attempt { try VirtualFileSystem.meshPath(path) } }),
            let animated = body.animation.animatedBoneMatrices,
            let cell = game.streamer.currentCellLocation
        else { return nil }
        return RagdollActorPose(
            reference: .playerReference,
            cell: cell,
            scale: body.assembly.visual.heightScale,
            actorToWorld: body.transform,
            skeletonMeshPath: skeletonPath,
            skeleton: body.animation.skeleton,
            animatedBoneMatrices: animated,
            attachments: body.assembly.visual.attachments
        )
    }

    /// Membership in `raisedEvents` after the raise is the graph's own answer.
    public func raisePlayerGraphEvent(_ name: String) -> Bool {
        guard let gameSession = game.gameSession else { return false }
        gameSession.locomotion.raise(name)
        return gameSession.locomotion.status.raisedEvents.contains(name)
    }

    public func restartPlayerGraph() {
        game.gameSession?.locomotion.restartGraphs()
        game.gameSession?.setDownedView(.drop)
    }

    var ragdollStepWorld: DynamicStepWorld {
        game.streamer.surfaceStepWorld(player: game.gameSession?.walkController.feetPosition)
    }

    public func unloadedActorHome(of key: ReferenceKey) -> CellSceneLocation? {
        let streamer = game.streamer
        guard
            streamer.referenceEntry(key: key) == nil,
            let placement = streamer.pluginPlacement(of: key), placement.entry.placedActor != nil
        else { return nil }
        return placement.home
    }
}

extension CellStreamerPort {
    /// The same static broadphase the player capsule queries, and the terrain. Small debris
    /// meets no actor. A ragdoll floats near the player only.
    func surfaceStepWorld(player: SIMD3<Float>?) -> DynamicStepWorld {
        DynamicStepWorld(
            staticCandidates: { [weak self] bounds in
                guard let self else { return [] }
                return collisionCandidates(overlapping: bounds)
                    .filter { $0.layer != DynamicBodyDefinition.smallDebrisLayer }
                    + terrainCollisionCandidates(overlapping: bounds)
            },
            water: DynamicWaterWorld(
                sample: { [weak self] point in self?.collision.water(at: point) }, player: player
            )
        )
    }
}
