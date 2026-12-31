// Publishes the collision bodies of the living actors near the camera, which the actor
// camera fade sweeps against, and what each actor's magic and scripts do to its drawn
// alpha (docs/skyrim/camera/actor-camera-fade.md).

import OpenSkyActorsInterface
import OpenSkyCells
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
public import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

/// What `ActorCameraBodiesAdapter` reads from the session.
@MainActor
public protocol ActorCameraBodiesHost: AnyObject, SendableMetatype {
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var magic: any MagicPort { get }
    var mountWorld: any MountWorldPort { get }
    var ragdoll: any RagdollPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    func animatedPose(for key: ReferenceKey) -> [String: float4x4]?
}

public final class ActorCameraBodiesAdapter {
    /// Actors farther than this beyond the sweep cannot touch it.
    static let reach: Float = 300

    public let game: any ActorCameraBodiesHost
    /// `fInvisibilityMaxRefraction`: how much a barely invisible actor bends the light.
    private let maximumRefraction: Float

    /// Without a stage, as in a test, it registers nothing.
    public init(game: any ActorCameraBodiesHost, stage: SessionStage?) {
        self.game = game
        maximumRefraction = (stage?.data.gameSettings)
            .map(InvisibilityRefraction.maximum(store:)) ?? InvisibilityRefraction.vanillaMaximum
        stage?.gameSession.frameSteps.register(.actorCameraBodies) { [weak self] _ in
            self?.publish()
        }
    }

    /// Each living actor but the player and the ridden mount, with its ragdoll bones where
    /// its animation holds them, or its movement capsule when it has no ragdoll.
    func publish() {
        guard let session = game.gameSession else { return }
        let actors = game.actorWorld.combatActors()
        session.actorLooks = looks(of: actors)
        guard session.movementMode.isPlayerControlled else {
            session.actorCameraBodies = []
            return
        }
        let feet = session.walkController.feetPosition
        let eye = session.freeFlyCamera.position
        let range = simd_distance(feet, eye) + Self.reach
        let mount = game.mountWorld.riddenMount
        session.actorCameraBodies = actors.compactMap { actor in
            guard
                actor.key != .player, actor.key != mount, !actor.isDead,
                simd_distance(actor.feet, feet) < range
            else { return nil }
            return candidate(for: actor)
        }
        .sorted { $0.formID < $1.formID }
    }

    /// The actors whose drawn alpha their magic or a script changes. Every loaded actor is
    /// at the high process level, the only one whose alpha the game sets.
    private func looks(
        of actors: [CombatActorObservation]
    ) -> [UInt32: ActorCameraFade.Look] {
        var looks: [UInt32: ActorCameraFade.Look] = [:]
        if var player = look(of: .player) {
            player.minimumAlpha = ActorCameraFade.playerMinimumAlpha
            looks[PlayerBody.referenceFormID] = player
        }
        for actor in actors where actor.key != .player {
            guard
                let look = look(of: actor.key),
                let entry = game.streamer.referenceEntry(key: actor.key)
            else { continue }
            looks[entry.formID.rawValue] = look
        }
        return looks
    }

    private func look(of key: ReferenceKey) -> ActorCameraFade.Look? {
        let scripted = game.scripts.bridge?.scriptedState(of: key)
        let alpha = scripted?.value(ScriptedStateName.alpha)
        let invisibility = game.actorWorld.actorValueHolder(for: key).flatMap {
            game.actorValues.runtime?.value(at: ActorValueIndex.invisibility, on: $0)
        } ?? 0
        let refraction = refraction(of: key, invisibility: invisibility)
        guard alpha != nil || invisibility > 0 || refraction != nil else { return nil }
        var look = ActorCameraFade.Look()
        look.invisibility = invisibility
        look.refraction = refraction
        look.scriptAlpha = alpha
        look.scriptFades = scripted?.flag(ScriptedStateName.alphaFades) == true
        return look
    }

    private func refraction(of key: ReferenceKey, invisibility: Float) -> Float? {
        let effects = game.magic.archetypeActions.invisibilityEffects(on: key)
        guard var refraction = game.gameSession?.actorRefractions[key] else {
            // After a load, the effects of an actor give their value back a little later.
            guard effects.isEmpty || invisibility > 0 else { return nil }
            let first = InvisibilityRefraction(
                effects: effects, invisibility: invisibility, maximum: maximumRefraction
            )
            game.gameSession?.actorRefractions[key] = first
            return first.strength
        }
        refraction.follow(
            effects: effects, invisibility: invisibility, maximum: maximumRefraction
        )
        game.gameSession?.actorRefractions[key] = refraction
        return refraction.strength
    }

    private func candidate(for actor: CombatActorObservation) -> ActorCameraFade.Candidate? {
        let streamer = game.streamer
        guard
            let entry = streamer.referenceEntry(key: actor.key),
            let placed = entry.placedActor
        else { return nil }
        let formID = entry.formID.rawValue
        if
            let ragdoll = game.ragdoll.ragdollDefinition(of: actor.key),
            let pose = game.animatedPose(for: actor.key)
        {
            let frame = streamer.drawnFrame(
                of: actor.key,
                placed: placed.placement,
                scale: placed.scale
            )
            let bodies = ragdoll.worldCapsules(
                boneToActor: pose, actorToWorld: frame.actorToWorld, scale: frame.scale
            ).map { ActorCameraFade.Body(start: $0.start, end: $0.end, radius: $0.radius) }
            if !bodies.isEmpty {
                return ActorCameraFade.Candidate(formID: formID, bodies: bodies)
            }
        }
        let radius = actor.capsule.radius * actor.scale
        let height = actor.capsule.height * actor.scale
        let capsule = ActorCameraFade.Body(
            start: actor.feet + SIMD3(0, 0, radius),
            end: actor.feet + SIMD3(0, 0, max(height - radius, radius)),
            radius: radius, boundRadius: actor.capsule.centreHeight * actor.scale
        )
        return ActorCameraFade.Candidate(formID: formID, bodies: [capsule])
    }
}
