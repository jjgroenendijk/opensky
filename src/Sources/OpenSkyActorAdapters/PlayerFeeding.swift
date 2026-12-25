// The feeds a script starts: the vampire feed and the cannibal feed. The player is driven by
// the game until the feed ends (docs/skyrim/scripting/condition-functions-states.md#feeding).

import Foundation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `PlayerFeeding` reads from the session.
@MainActor
public protocol PlayerFeedingHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var crime: any CrimePort { get }
    var furniture: any FurniturePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var idleWorld: any IdleWorldPort { get }
    var perception: any PerceptionPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
}

final class PlayerFeeding {
    /// The events that finish the player's idle, and so a vampire feed: of the clips on a
    /// standing victim, and of any other clip.
    static let endEvents = ["VampireFeedEnd", "PickNewIdle"]

    private enum Phase {
        /// The weapon goes away first.
        case sheathing
        case feeding
        /// The next step ends the feed.
        case over
    }

    private struct Feed {
        let kind: ActorFeed
        let target: ReferenceKey
        /// A fight that starts later ends the feed.
        let wasFighting: Bool
        /// Where the player stands beside a sleeper.
        let side: FeedingBedSide?
        /// A victim that uses no furniture takes a paired clip.
        let isPaired: Bool
        var phase = Phase.sheathing
        /// The zooms before the feed forced a first-person view out.
        var forcedView: (target: Float, saved: Float)?
    }

    let game: any PlayerFeedingHost
    private let playIdle: (ActorFeed, ReferenceKey, ReferenceKey) -> Bool
    private var feed: Feed?

    /// `playIdle` plays a feed's idle tree on an actor with a target.
    init(
        game: any PlayerFeedingHost,
        playIdle: @escaping (ActorFeed, ReferenceKey, ReferenceKey) -> Bool
    ) {
        self.game = game
        self.playIdle = playIdle
    }

    /// What the player feeds on now, as the game drives it.
    var current: ActorFeed? {
        feed?.kind
    }

    /// False when `target` does not fit the feed, or its clip cannot start.
    func start(_ kind: ActorFeed, by actor: ReferenceKey, on target: ReferenceKey) -> Bool {
        guard fits(target, for: kind) else { return false }
        guard actor == .player else { return play(kind, by: actor, on: target) }
        guard feed == nil else { return false }
        let used = kind == .vampire ? game.furniture.occupancies[target] : nil
        let isAsleep = used?.seat.seat.animationType == FurnitureSeat.sleepAnimation
        let side = isAsleep ? used.flatMap(bedSide) : nil
        guard !isAsleep || side != nil else { return false }
        feed = Feed(
            kind: kind, target: target, wasFighting: isFighting, side: side,
            isPaired: kind == .vampire && used == nil
        )
        if let side {
            stand(at: side)
        }
        if kind == .vampire {
            forceThirdPerson()
        }
        advance()
        return feed != nil
    }

    /// One step of the player's feed.
    func advance() {
        guard let feed else { return }
        guard !isInterrupted(feed) else {
            stop()
            return
        }
        switch feed.phase {
        case .sheathing: sheatheThenPlay(feed)
        case .feeding, .over: goOn(feed)
        }
    }

    func handle(event: String, from actor: ReferenceKey) {
        guard
            actor == .player, feed?.phase == .feeding,
            Self.endEvents.contains(where: {
                event.caseInsensitiveCompare($0) == .orderedSame
            })
        else { return }
        feed?.phase = .over
    }

    /// Hands the player back to the controls and to the view from before the feed.
    func stop() {
        guard let ended = feed else { return }
        feed = nil
        if ended.side != nil {
            game.idleWorld.idles.recordFurniture(.player, use: nil)
        }
        guard
            let view = ended.forcedView, let session = game.gameSession,
            session.movementMode == .thirdPerson
        else { return }
        session.motion.setThirdPersonZoom(target: view.target, saved: view.saved)
        session.setMovementMode(.walk)
    }

    private var isFighting: Bool {
        game.combat.loop?.isPlayerInCombat == true
    }

    /// A player who got away from the bed comes back to it, and its clip is asked for again.
    private func goOn(_ feed: Feed) {
        if
            let side = feed.side, let feet = game.gameSession?.walkController.feetPosition,
            side.isLeft(by: feet)
        {
            stand(at: side)
            self.feed?.phase = .sheathing
            sheatheThenPlay(feed)
        } else if feed.phase == .over {
            stop()
            checkForWitnesses(of: feed)
        }
    }

    private func sheatheThenPlay(_ feed: Feed) {
        if let melee = game.combat.melee, melee.state.drawState != .sheathed {
            if melee.state.drawState == .drawn {
                melee.setWeaponDrawn(false)
            }
            return
        }
        guard play(feed.kind, by: .player, on: feed.target) else {
            clipRefused(feed)
            return
        }
        self.feed?.phase = feed.kind == .vampire ? .feeding : .over
    }

    /// Only a clip for the player alone counts as finished, so its feed ends a step later.
    private func clipRefused(_ feed: Feed) {
        guard feed.kind == .cannibal || feed.isPaired else {
            self.feed?.phase = .over
            return
        }
        checkForWitnesses(of: feed)
        stop()
    }

    private func play(
        _ kind: ActorFeed, by actor: ReferenceKey, on target: ReferenceKey
    ) -> Bool {
        guard playIdle(kind, actor, target) else { return false }
        if kind == .cannibal {
            game.scripts.bridge?.updateScriptedState(of: target) {
                $0.setFlag(ScriptedStateName.eaten, true)
            }
        }
        return true
    }

    /// The vampire feed needs a living target, and the cannibal feed a body nobody ate from.
    private func fits(_ target: ReferenceKey, for kind: ActorFeed) -> Bool {
        switch kind {
        case .vampire: target == .player || isAlive(target)
        case .cannibal:
            game.actorWorld.combatActor(key: target)?.isDead == true
                && game.scripts.bridge?.scriptedState(of: target)
                .flag(ScriptedStateName.eaten) != true
        }
    }

    private func isAlive(_ target: ReferenceKey) -> Bool {
        game.actorWorld.combatActor(key: target)?.isDead == false
    }

    private func isInterrupted(_ feed: Feed) -> Bool {
        if isFighting, !feed.wasFighting {
            return true
        }
        guard feed.kind == .vampire else { return false }
        return !isAlive(feed.target) || game.worldState
            .component(ReferenceEnableState.self, for: feed.target)?.isEnabled == false
    }

    private func forceThirdPerson() {
        guard let session = game.gameSession, session.movementMode == .walk else { return }
        let motion = session.motion
        feed?.forcedView = (motion.thirdPersonTargetZoom, motion.thirdPersonSavedZoom)
        session.setMovementMode(.thirdPerson)
        motion.setThirdPersonZoom(
            target: PointOfViewToggle.closestZoom, saved: motion.thirdPersonSavedZoom
        )
    }

    /// The player's teammates and summons do not count as witnesses.
    private func checkForWitnesses(of feed: Feed) {
        guard feed.kind == .vampire else { return }
        let bridge = game.scripts.bridge
        let commanders = game.combat.loop?.commanders ?? [:]
        let witnesses = game.perception.runtime?.observersDetecting(.player) ?? []
        guard
            witnesses.contains(where: {
                isAlive($0) && commanders[$0] != .player && bridge?.scriptedState(of: $0)
                    .flag(ScriptedStateName.playerTeammate) != true
            })
        else { return }
        game.crime.reportVampireFeed(on: feed.target)
    }
}

extension PlayerFeeding {
    private func bedSide(of used: FurnitureOccupancy) -> FeedingBedSide? {
        let furniture = used.seat.furniture
        let seats = game.streamer.referenceEntry(key: furniture)
            .flatMap { game.streamer.residentInteraction(reference: $0.formID)?.seats }
        return FeedingBedSide.pick(
            sleeper: used, seats: seats ?? [used.seat.seat],
            player: game.gameSession?.walkController.feetPosition ?? .zero
        )
    }

    /// The player takes the place, and the idle's conditions read its side.
    private func stand(at side: FeedingBedSide) {
        game.idleWorld.idles.recordFurniture(.player, use: side.use)
        guard let session = game.gameSession else { return }
        session.placePlayerFeet(at: side.feet)
        session.freeFlyCamera.yaw = NPCYawMath.yaw(fromHeading: side.seat.heading)
    }
}
