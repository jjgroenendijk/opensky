// Runs what the social pass decided: story events, topic lines, head turns, and the
// hold and walk of an actor. docs/skyrim/dialogue/random-conversations.md.

import Foundation
import OpenSkyAIPackages
import OpenSkyConditions
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyQuestsInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `StorySocialActsAdapter` drives in the session.
@MainActor
public protocol StorySocialActsHost: AnyObject, SendableMetatype {
    var actorGraphWorld: any ActorGraphWorldPort { get }
    var aiWorld: any AIWorldPort { get }
    var furniture: any FurniturePort { get }
    var headTracking: any HeadTrackingPort { get }
    var packages: any PackagePort { get }
    var runtimeState: any RuntimeStatePort { get }
    var storyManager: any StoryManagerPort { get }
    var streamer: any CellStreamerPort { get }
}

/// Part of `StoryWorldAdapter`, over its own narrow host.
public struct StorySocialActsAdapter {
    public let game: any StorySocialActsHost
    public let ambientTalk: StoryAmbientTalkAdapter

    /// How long a social look holds before the head goes back to its default. The pass
    /// renews it while the reason lasts.
    static let lookSeconds: Float = 10

    public func tick() {
        run(game.storyManager.social.tick())
    }

    func run(_ commands: [SocialEventCommand]) {
        for command in commands where !move(command) {
            switch command {
            case let .reportStoryEvent(event):
                report(event)
            case let .say(subtype, speaker, lookAt):
                ambientTalk.sayTopic(subtype, speaker: speaker, lookAt: lookAt)
            case let .look(actor, target):
                look(actor, at: target)
            case let .defaultLook(actor, target):
                game.headTracking.setDefaultLookTarget(target, for: actor)
            case let .hold(actor):
                game.packages.holdCommanded(actor)
            case let .release(actor):
                game.packages.releaseCommanded(actor)
            case let .standUp(actor):
                game.furniture.stand(actor)
            case let .face(actor, point):
                face(actor, toward: point)
            case let .sheathe(actor):
                _ = game.actorGraphWorld.graphs.raise(Self.sheatheEvent, on: actor)
            case .walk, .backOff, .stopWalking, .halt: break
            }
        }
    }

    /// Starts or stops a walk. False for every other command.
    private func move(_ command: SocialEventCommand) -> Bool {
        switch command {
        case let .walk(actor, point):
            walk(actor, to: point, gait: packageGait(of: actor) ?? .walk)
        case let .backOff(actor, point):
            walk(actor, to: point, gait: .walk)
        case let .stopWalking(actor):
            game.aiWorld.stopPackageActor(actor)
            game.packages.releaseCommanded(actor)
        case let .halt(actor):
            // One that was near the body from the start never walked, so nothing holds it yet.
            game.packages.holdCommanded(actor)
            game.aiWorld.stopPackageActor(actor)
        default: return false
        }
        return true
    }

    private func walk(_ actor: ReferenceKey, to point: SIMD3<Float>, gait: LocomotionGait) {
        game.packages.holdCommanded(actor)
        _ = game.aiWorld.movePackageActor(PackageMove(actor, to: point, gait: gait))
    }

    /// The preferred speed of the actor's package, when it has one.
    private func packageGait(of actor: ReferenceKey) -> LocomotionGait? {
        game.packages.runtime?.currentPackage(for: actor)
            .flatMap { PackageOverrideExecution.gait(of: $0.package.general) }
    }

    private func look(_ actor: ReferenceKey, at target: ReferenceKey?) {
        guard let target else { return game.headTracking.clearLook(.actor, for: actor) }
        game.headTracking.setLook(target, in: .actor, for: actor, seconds: Self.lookSeconds)
    }

    private func report(_ event: StoryEventData) {
        if event.event == "ADIA", let speaker = event.actor1, let partner = event.actor2 {
            ambientTalk.noteConversation(of: speaker, with: partner)
        }
        let social = game.storyManager.social
        game.storyManager.sendLocated(event, answer: { started in
            social.storyEventAnswered(event, startedQuest: started)
        }, context: { [game] in
            game.runtimeState.conditionContext()
        })
    }

    static let sheatheEvent = "Unequip"
    /// How near the heading a watcher's turn to the fight ends, in radians.
    static let faceToleranceDegrees: Float = 5

    private func face(_ actor: ReferenceKey, toward point: SIMD3<Float>) {
        guard let feet = game.streamer.npcTransform(for: actor)?.placement.position else { return }
        let heading = atan2(point.x - feet.x, point.y - feet.y)
        _ = game.streamer.turnActor(
            actor,
            toHeading: heading,
            within: MatrixMath.radians(fromDegrees: Self.faceToleranceDegrees),
            pace: .plain
        )
    }
}
