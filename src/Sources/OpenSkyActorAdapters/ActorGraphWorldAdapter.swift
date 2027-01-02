// App side of the per-actor behaviour graphs: hands the coordinator the loaded actors
// and their race graphs, steps it in the world update, and sends each fired event to
// sounds, footsteps, and Papyrus. The rules live in `ActorGraphCoordinator`
// (docs/skyrim/animation/actor-graphs.md).

public import OpenSkyActorPresentation
import OpenSkyAIPackages
import OpenSkyAudio
import OpenSkyBehavior
import OpenSkyCells
import OpenSkyCombatInterface
public import OpenSkyConditions
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `ActorGraphWorldAdapter` reads from the session. `GameViewController` conforms.
@MainActor
public protocol ActorGraphWorldHost: AnyObject, SendableMetatype {
    var actorGraphs: any ActorGraphPort { get }
    var actorWorld: any ActorWorldPort { get }
    var audioFileSystem: (any GameFileSource)? { get }
    var dragonFlight: any DragonFlightPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var idleWorld: any IdleWorldPort { get }
    var inventory: any InventoryPort { get }
    var loadingScreens: any LoadingScreenPort { get }
    var objectAnimationWorld: any ObjectAnimationWorldPort { get }
    var ragdoll: any RagdollPort { get }
    var streamer: any CellStreamerPort { get }
    var vehicleWorld: any VehicleWorldPort { get }
}

/// What the graph events need from magic: the NPC voice cast.
@MainActor
public protocol ActorGraphVoiceHost: AnyObject, SendableMetatype {
    var magic: any MagicPort { get }
}

public final class ActorGraphWorldAdapter {
    public let game: any ActorGraphWorldHost
    public var graphs: any ActorGraphPort {
        game.actorGraphs
    }

    public let state = ActorGraphPartState()

    public static let settings: Set<PlayerSettingID> = [
        .actorGraphs, .actorGraphFullRateDistance, .actorGraphDistance
    ]

    public let graphEventsHost: any ActorGraphGraphEventsHost
    let voiceHost: any ActorGraphVoiceHost

    public var graphEvents: ActorGraphGraphEventsAdapter {
        ActorGraphGraphEventsAdapter(
            game: graphEventsHost,
            state: state,
            voice: voiceHost.magic.shoutVoice
        )
    }

    public init(game: some ActorGraphWorldHost & ActorGraphGraphEventsHost & ActorGraphVoiceHost) {
        graphEventsHost = game
        voiceHost = game
        self.game = game
    }

    /// One NPC mover's drive, as its graph's locomotion inputs.
    public func drive(_ update: NPCLocomotionDriveUpdate) {
        let moving = update.intent != .still
        state.gaits[update.actor] = update.footstepGait
        state.groundMaterials[update.actor] = update.groundMaterial
        var motion = ActorGraphMotion(
            isMoving: moving,
            isSprinting: moving && update.gait == .sprint,
            isSneaking: update.gait == .sneak
        )
        motion.direction = ActorGraphMotion.direction(
            along: SIMD2(update.intent.moveRight, update.intent.moveForward)
        )
        graphs.setMotion(motion, for: update.actor)
    }

    /// Every running graph's variables: the actors', the player's of the view in use, and an
    /// animated object's (docs/skyrim/scripting/condition-functions.md#graph-variables).
    public func graphVariableResolution() -> GraphVariableResolution {
        var resolution = graphs.variableResolution(
            player: game.gameSession?.viewedPlayerGraph?.variables
        )
        resolution.objectGraph = { [weak game] reference in
            guard
                let game,
                let formID = game.streamer.referenceEntry(key: reference)?.formID.rawValue
            else { return nil }
            let objects = game.objectAnimationWorld.objects
            return ObjectGraphVariables { objects.variable(named: $0, on: formID) }
        }
        return resolution
    }
}

/// The variables of an animated object's graph. A name or a graph it lacks gives nil.
nonisolated private struct ObjectGraphVariables: GraphVariableReading {
    let value: @MainActor @Sendable (String) -> BehaviorVariableValue?

    func graphVariableInt(_ name: String) -> Int? {
        MainActor.assumeIsolated { value(name)?.intValue }
    }

    func graphVariableFloat(_ name: String) -> Float? {
        MainActor.assumeIsolated { value(name)?.realValue }
    }
}

extension ActorGraphWorldAdapter: ActorGraphWorld {
    public func animationWaitFinished(token: UInt64, fired: Bool) {
        game.objectAnimationWorld.answerWait(token: token, fired: fired)
    }

    public func actorGraphCandidates() -> [ActorGraphCandidate] {
        GraphReads(owner: self).candidates()
    }

    public func canRunGraph(_ actor: ReferenceKey) -> Bool {
        graphs.isEnabled && GraphReads(owner: self).graph(of: actor) != nil
    }

    public func locomotionEvent(
        _ action: LocomotionAction, of actor: ReferenceKey, facts: LocomotionActionFacts
    ) -> String? {
        game.idleWorld.idles.locomotionEvent(action, for: actor, facts: facts)
    }

    public var isActorGraphWorldCovered: Bool {
        game.loadingScreens.isCovering
    }

    public var actorGraphViewer: SIMD3<Float>? {
        game.gameSession?.freeFlyCamera.position
    }

    /// A seat, a furniture clip, a paired clip, or a flight already places the actor.
    public func applyRootMotion(_ step: ActorRootMotionStep, to actor: ReferenceKey) {
        GraphReads(owner: self).applyRootMotion(step, to: actor)
    }
}

extension ActorGraphWorldAdapter {
    /// Which actors get a graph, and when a graph's root motion moves its actor.
    struct GraphReads {
        let owner: ActorGraphWorldAdapter

        func candidates() -> [ActorGraphCandidate] {
            let game = owner.game
            let airborne = game.streamer.npcMovement.airborneActors()
            return game.actorWorld.combatActors().compactMap { actor in
                guard
                    let (graph, scale) = graph(of: actor.key), let path = graph.path
                else { return nil }
                var candidate = ActorGraphCandidate(
                    key: actor.key, projectPath: path, feet: actor.feet,
                    rotationZ: actor.heading, weight: graph.weight, scale: scale
                )
                candidate.wornWeaponAdjust = owner.graphEvents.wornWeaponAdjust(of: actor.key)
                candidate.isFlying = game.dragonFlight.phase(of: actor.key).isFlying
                    // Far away too: only an event of the clip ends the way on or off the mount.
                    || changesSeat(actor.key)
                if !candidate.isFlying {
                    candidate.footing = footing(
                        of: actor.key, isOffGround: airborne.contains(actor.key)
                    )
                }
                return candidate
            }
        }

        /// A mover that has not found its ground yet does not fall, so it is not in the air.
        private func footing(of actor: ReferenceKey, isOffGround: Bool) -> ActorFooting {
            let movement = owner.game.streamer.npcMovement
            guard !movement.isSwimming(actor) else { return ActorFooting(isSwimming: true) }
            guard isOffGround else { return ActorFooting() }
            let speed = movement.plannedVelocity(of: actor).z
            return ActorFooting(isInAir: speed != 0, verticalVelocity: speed)
        }

        /// The project of a loaded actor. A rider plays the rider clips of its mount's gait
        /// instead of a graph, but not while it gets on or off.
        func graph(
            of actor: ReferenceKey
        ) -> (graph: ActorGraphBase, scale: Float)? {
            guard
                !playsRiderClips(actor),
                let placed = owner.game.streamer.residentActorEntry(key: actor)?.placedActor,
                let base = owner.graphEvents.graphBase(of: actor, base: placed.base),
                base.path != nil
            else { return nil }
            return (base, placed.scale)
        }

        func playsRiderClips(_ actor: ReferenceKey) -> Bool {
            owner.game.vehicleWorld.vehicles.core.links[actor] != nil && !changesSeat(actor)
        }

        private func changesSeat(_ actor: ReferenceKey) -> Bool {
            let vehicles = owner.game.vehicleWorld
            return vehicles.isGettingOn(actor) || vehicles.isGettingOff(actor)
        }

        func applyRootMotion(_ step: ActorRootMotionStep, to actor: ReferenceKey) {
            let game = owner.game
            let idles = game.idleWorld.idles
            // A paired clip's root X and Y turns add to the tilt; the pair places the body.
            if idles.pairs.contains(where: { $0.lead == actor || $0.partner == actor }) {
                guard step.tiltTurn != .zero else { return }
                game.streamer.actors.adjustTilt(
                    of: actor, adding: step.tiltTurn, clearingUnflagged: false
                )
                return
            }
            guard
                idles.furnitureResolution.uses[actor] == nil, idles.rootMotion(of: actor) == nil,
                game.dragonFlight.phase(of: actor) == .grounded
            else { return }
            game.streamer.moveStandingActor(
                actor, by: step.displacement, turning: step.headingTurn
            )
        }
    }
}

extension ActorGraphWorldAdapter {
    public func actorLoadedWithoutGraph(_ actor: ReferenceKey, hasNode: (String) -> Bool) {
        game.ragdoll.finishRise(of: actor)
        guard let base = game.streamer.referenceEntry(key: actor)?.placedActor?.base else { return }
        game.inventory.pruneEmbeddedWeapons(of: base, hasNode: hasNode)
    }
}

extension ActorGraphWorldAdapter: ActorGraphWorldPort {}
