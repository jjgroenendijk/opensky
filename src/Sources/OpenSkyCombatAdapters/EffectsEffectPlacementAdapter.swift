import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyCells
import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyEffects
import OpenSkyFormatsAnimation
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

/// What `EffectsEffectPlacementAdapter` reads from the session.
@MainActor
public protocol EffectsEffectPlacementHost: AnyObject, SendableMetatype {
    var combat: any CombatPort { get }
    func actorPlayback(for key: ReferenceKey) -> (any ActorAnimationPlaybackPort)?
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var audio: any AudioPort { get }
    var effects: any EffectsPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var renderer: (any RendererPort)? { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `EffectsWorldAdapter`, over its own narrow host.
public struct EffectsEffectPlacementAdapter {
    public let game: any EffectsEffectPlacementHost
    public let state: EffectsPartState
}

extension EffectsEffectPlacementAdapter {
    var effectCamera: VisualEffectRuntime.CameraPose? {
        game.renderer.map { .init(eye: $0.camera.eye, target: $0.camera.target) }
    }

    /// An actor's feet turned to its facing; the player's turn with the camera.
    public func effectTransform(of actor: ReferenceKey) -> float4x4? {
        if actor == .player {
            guard
                let renderer = game.renderer,
                let gameSession = game.gameSession else { return nil }
            let look = renderer.camera.target - renderer.camera.eye
            return Self.transform(
                feet: gameSession.locomotion.status.feetPosition,
                heading: CombatActorObservation.heading(fromYaw: atan2(look.y, look.x))
            )
        }
        guard let observed = game.actorWorld.combatActor(key: actor) else {
            // A script plays effects on objects too; they stand where their record and
            // the session's moves put them.
            return game.scripts.bridge?.referenceState(for: actor).map {
                MatrixMath.placement(
                    position: $0.transform.position, rotation: $0.transform.rotation, scale: 1
                )
            }
        }
        return Self.transform(feet: observed.feet, heading: observed.heading)
    }

    /// Where an actor's centre sits, as a share of its height above the feet.
    static let centreShare: Float = 0.5

    /// An actor's feet plus half its height, or its feet when dead; an object's position.
    public func effectCentre(of reference: ReferenceKey) -> SIMD3<Float>? {
        if reference == .player, let gameSession = game.gameSession {
            let walk = gameSession.walkController
            return walk.feetPosition + SIMD3(0, 0, walk.capsule.height * Self.centreShare)
        }
        if let observed = game.actorWorld.combatActor(key: reference) {
            let height = observed.capsule.height * observed.scale
            return observed.feet + SIMD3(0, 0, observed.isDead ? .zero : height * Self.centreShare)
        }
        return effectTransform(of: reference).map {
            SIMD3($0.columns.3.x, $0.columns.3.y, $0.columns.3.z)
        }
    }

    /// The pose in model space, placed where the actor is drawn now.
    public func effectBones(of actor: ReferenceKey) -> [String: float4x4] {
        if actor == .player {
            // In first person the hand art hangs on the arms' magic nodes, which share the
            // body's names (docs/skyrim/magic/spellcasting.md#hand-art-and-casting-light).
            if
                game.renderer?.areFirstPersonArmsVisible == true,
                let arms = game.gameSession?.playerFirstPersonRig,
                let bones = arms.animation.animatedBonesByName
            {
                return bones.mapValues { arms.transform * $0 }
            }
            // The player's body is not a placed actor: its own rig holds the pose.
            guard
                let session = game.gameSession, let body = session.playerBody,
                let bones = session.playerAnimation?.animatedBonesByName
            else { return [:] }
            return bones.mapValues { body.transform * $0 }
        }
        guard
            let renderer = game.renderer, let playback = game.actorPlayback(for: actor),
            let pose = playback.skeletonPose(at: renderer.animationTime),
            let state = game.scripts.bridge?.referenceState(for: actor)
        else { return [:] }
        let toWorld = game.streamer.drawnFrame(of: actor, stored: state.transform).actorToWorld
        return pose.named.mapValues { toWorld * $0 }
    }

    /// The projectiles that hang where they hit. The first-person view shows none on the
    /// player, whose body it does not show.
    func hungModels() -> [VisualEffectModel] {
        let hung = game.combat.hungProjectiles
        guard !hung.isEmpty else { return [] }
        var nodes: [ReferenceKey: [String: float4x4]] = [:]
        for actor in Set(hung.compactMap(\.actor)) {
            let isHidden = actor == .player && game.renderer?.areFirstPersonArmsVisible == true
            nodes[actor] = isHidden ? [:] : effectBones(of: actor)
        }
        return hung.compactMap { projectile in
            projectile.transform(nodes: projectile.actor.flatMap { nodes[$0] } ?? [:]).map {
                var model = VisualEffectModel(
                    path: projectile.model, transform: $0,
                    instanceID: Self.hungInstanceBase + projectile.id
                )
                model.hidesTrail = true
                model.alphaFade = projectile.fade ?? 0
                return model
            }
        }
    }

    /// Above the instance ids of the beams.
    static let hungInstanceBase = (1 << 30) + (1 << 28) + (1 << 27)

    /// The posed skeleton's bone segments in world space, for effect shader particles.
    public func effectBoneSegments(of actor: ReferenceKey) -> ParticleBoneSegments? {
        if actor == .player {
            guard
                let session = game.gameSession, let body = session.playerBody,
                let animation = session.playerAnimation,
                let matrices = animation.animatedBoneMatrices
            else { return nil }
            return ParticleBoneSegments(
                matrices: matrices, parents: animation.skeleton.parentIndices,
                toWorld: body.transform, names: animation.skeleton.boneNames
            )
        }
        guard
            let renderer = game.renderer, let playback = game.actorPlayback(for: actor),
            let pose = playback.skeletonPose(at: renderer.animationTime),
            let state = game.scripts.bridge?.referenceState(for: actor)
        else { return nil }
        let toWorld = game.streamer.drawnFrame(of: actor, stored: state.transform).actorToWorld
        return ParticleBoneSegments(
            matrices: pose.matrices, parents: playback.poseParents, toWorld: toWorld,
            names: pose.bones.names
        )
    }

    public func membraneTarget(of actor: ReferenceKey) -> MembraneTarget? {
        switch actor {
        case .player: .player
        case let .plugin(_, objectID): .actor(objectID)
        default: nil
        }
    }

    public func detonateEffectExplosion(_ explosion: ReferenceKey, at position: SIMD3<Float>) {
        guard let spec = game.combat.explosions.spec(for: explosion) else { return }
        game.combat.explosions.detonate(spec, at: position, cause: .spell)
    }

    /// The blast sits the spec's vertical offset share of the actor's height above its feet.
    public func detonateEffectExplosion(_ blast: EffectExplosion) {
        ActorBlasts(owner: self).detonate(blast)
    }

    /// An actor's model looks along +Y, and a heading turns it clockwise.
    static func transform(feet: SIMD3<Float>, heading: Float) -> float4x4 {
        var matrix = float4x4(ActorGraphCore.worldRotation(placementRotationZ: heading))
        matrix.columns.3 = SIMD4(feet, 1)
        return matrix
    }

    /// A load stops the heartbeat at once and forgets the last health, as the game does.
    public func resetHealthCues() {
        game.audio.soundDirector?.stopScriptSound(state.heartbeatSound)
        state.heartbeatSound = 0
        game.effects.resetHealthCues()
    }

    /// A new game fades the heartbeat out, as the game does on a start.
    public func fadeOutHealthCues() {
        game.audio.soundDirector?.fadeOutScriptSound(
            state.heartbeatSound, seconds: PlayerHealthCues.heartbeatFadeSeconds
        )
        state.heartbeatSound = 0
        game.effects.resetHealthCues()
    }

    func stepHealthCues(_ seconds: Float, gameSession: GameSession) {
        guard let values = game.actorValues.runtime else { return }
        let director = game.audio.soundDirector
        let share = PlayerHealthCues.share(
            current: values.current(of: .player).health,
            maximum: values.permanentMaximum(of: .health, for: .player)
        )
        let playing = state.heartbeatSound != 0 && director?
            .isScriptSoundPlaying(state.heartbeatSound) == true
        let change = game.effects.stepHealthCues(
            share: share, seconds: seconds, heartbeatPlaying: playing,
            imageSpace: &gameSession.imageSpace
        )
        guard let change, let director else { return }
        switch change {
        case let .start(heartbeat):
            director.stopScriptSound(state.heartbeatSound)
            state.heartbeatSound = 0
            guard let sound = game.effects.heartbeatSound(heartbeat) else { return }
            state.heartbeatSound = director.playScriptSound(
                formID: sound, at: state.cameraPosition ?? .zero
            )
        case .fadeOut:
            director.fadeOutScriptSound(
                state.heartbeatSound, seconds: PlayerHealthCues.heartbeatFadeSeconds
            )
            state.heartbeatSound = 0
        }
    }
}

extension EffectsEffectPlacementAdapter {
    /// Explosions that go off on an actor's body.
    struct ActorBlasts {
        let owner: EffectsEffectPlacementAdapter
    }
}

extension EffectsEffectPlacementAdapter.ActorBlasts {
    func detonate(_ blast: EffectExplosion) {
        let combat = owner.game.combat
        guard
            var spec = combat.explosions.spec(for: blast.explosion),
            let body = blast.actor == .player
            ? MeleeTarget(
                key: .player, feet: combat.meleeAttacker.feet,
                capsule: combat.meleeAttacker.capsule
            )
            : combat.projectileTargets().first(where: { $0.key == blast.actor })
        else { return }
        spec.radius = blast.radius ?? spec.radius
        spec.isHostile = blast.isHostile
        let lift = body.capsule.height * spec.verticalOffset
        combat.explosions.detonate(
            spec, at: body.feet + SIMD3(0, 0, lift), cause: .spell,
            origin: ExplosionOrigin(shooter: blast.caster, rotation: rotation(of: blast))
        )
    }

    /// The turn of the caster's casting node; without one the explosion has no rotation.
    private func rotation(of blast: EffectExplosion) -> SIMD3<Float> {
        guard
            let node = blast.hand?.magicNode,
            let bone = owner.effectBones(of: blast.caster)[node]
        else { return .zero }
        return MatrixMath.eulerAngles(of: MatrixMath.orientation(of: bone))
    }
}
