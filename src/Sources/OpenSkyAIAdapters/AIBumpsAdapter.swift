import OpenSkyActorPresentation
import OpenSkyActorsInterface
public import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyNavigation
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `AIBumpsAdapter` reads from the session.
@MainActor
public protocol AIBumpsHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var dialogue: any DialoguePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var idleWorld: any IdleWorldPort { get }
    var packages: any PackagePort { get }
    var storyWorld: any StoryWorldPort { get }
    var streamer: any CellStreamerPort { get }
    var vehicleWorld: any VehicleWorldPort { get }
}

/// Part of `AIWorldAdapter`, over its own narrow host.
public struct AIBumpsAdapter {
    public let game: any AIBumpsHost
}

extension AIBumpsAdapter {
    /// Extra room past the two capsules that still counts as a touch, in units.
    public static let bumpSlack: Float = 4
    /// A player at least this fast bumps hard, in units per second.
    static let bigBumpSpeed: Float = 600
    private static let fullTurn: Float = 360

    public func advanceBumps() {
        guard let gameSession = game.gameSession else { return }
        let actors = game.actorWorld.combatActors()
        let bumper = bumper(gameSession, among: actors)
        let loop = game.combat.loop
        let busy = game.storyWorld.scenes.actorsInScenes()
        let contacts = actors.compactMap { actor -> BumpContact? in
            guard
                actor.key != bumper.mount,
                !actor.isDead, !busy.contains(actor.key),
                actor.key != game.dialogue.conversationSpeaker,
                loop?.phase(of: actor.key)?.isEngaged != true
            else { return nil }
            let offset = actor.feet - bumper.feet
            let reach = bumper.radius + actor.capsule.radius * actor.scale + Self.bumpSlack
            guard
                simd_length(SIMD2(offset.x, offset.y)) <= reach,
                abs(offset.z) < bumper.height
            else { return nil }
            var contact = BumpContact(
                actor: actor.key, actorFeet: actor.feet, playerFeet: bumper.feet
            )
            contact.isBig = bumper.isFast
            contact.direction = Self.direction(from: actor, to: bumper.feet)
            return contact
        }
        for command in game.packages.advanceBumps(contacts, now: game.storyWorld.sceneSeconds) {
            switch command {
            case let .speak(actor): game.storyWorld.sayOwnLine(.bump, speaker: actor)
            case let .react(actor, direction, isSmall):
                game.idleWorld.idles.react(to: .bump(
                    of: actor, direction: direction, isSmall: isSmall
                ))
            case let .move(actor, goal): _ = game.streamer.actors.moveActor(actor, to: goal)
            }
        }
    }

    /// The body that walks into the NPCs: the player, or the horse under it.
    private struct Bumper {
        var mount: ReferenceKey?
        var feet: SIMD3<Float>
        var radius: Float
        var height: Float
        var isFast: Bool
    }

    private func bumper(
        _ gameSession: any GameSessionPort, among actors: [CombatActorObservation]
    ) -> Bumper {
        let player = gameSession.walkController
        let status = gameSession.locomotion.status
        let isFast = status.gait == .sprint
            || simd_length(status.horizontalVelocity) >= Self.bigBumpSpeed
        var bumper = Bumper(
            mount: game.vehicleWorld.vehicles.core.mounts[.player], feet: player.feetPosition,
            radius: player.capsule.radius, height: player.capsule.height, isFast: isFast
        )
        if let mount = actors.first(where: { $0.key == bumper.mount }) {
            bumper.feet = mount.feet
            bumper.radius = mount.capsule.radius * mount.scale
        }
        return bumper
    }

    /// Degrees from 0 to 360, clockwise from the actor's facing to `point`.
    static func direction(from actor: CombatActorObservation, to point: SIMD3<Float>) -> Float {
        let offset = point - actor.feet
        let angle = MatrixMath.degrees(fromRadians: atan2(offset.x, offset.y) - actor.heading)
        let turned = angle.truncatingRemainder(dividingBy: fullTurn)
        return turned < 0 ? turned + fullTurn : turned
    }

    /// The living actors and the player, for walkers to steer around. Each mover is
    /// dropped from this list by the movement runtime, which knows who walks. A rider
    /// is left out: it takes up its vehicle's space, and a horse must not steer around
    /// the rider in its own saddle.
    public func standingActors() -> [NPCNeighbour] {
        let links = game.vehicleWorld.vehicles.core.links
        var actors = game.actorWorld.combatActors().filter {
            !$0.isDead && links[$0.key] == nil
        }.map {
            var actor = NPCNeighbour(
                key: $0.key, position: SIMD2($0.feet.x, $0.feet.y),
                radius: $0.capsule.radius * max($0.scale, 0)
            )
            if let half = game.streamer.npcBodyHalfExtents?($0.key) {
                actor.halfSize = SIMD2(half.x, half.y) * max($0.scale, 0)
            }
            actor.span = $0.feet.z ... $0.feet.z + $0.capsule.height * max($0.scale, 0)
            return actor
        }
        if links[.player] == nil, let feet = game.gameSession?.locomotion.status.feetPosition {
            var player = NPCNeighbour(
                key: .player, position: SIMD2(feet.x, feet.y),
                radius: PlayerCapsule.standard.radius
            )
            player.span = feet.z ... feet.z + PlayerCapsule.standard.height
            player.velocity = game.gameSession?.locomotion.status.horizontalVelocity ?? .zero
            actors.append(player)
        }
        return actors
    }
}
