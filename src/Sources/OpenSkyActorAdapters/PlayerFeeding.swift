// The feeds a script starts: the vampire feed and the cannibal feed. The player is driven by
// the game until the feed ends (docs/skyrim/scripting/condition-functions-states.md#feeding).

import Foundation
import OpenSkyActorsInterface
import OpenSkyCombatInterface
public import OpenSkyFormatsESM
import OpenSkyPlayer
import OpenSkyRenderCore
public import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldState

/// What `PlayerFeeding` reads from the session.
@MainActor
public protocol PlayerFeedingHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var crime: any CrimePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var idleWorld: any IdleWorldPort { get }
    var perception: any PerceptionPort { get }
    var scripts: any ScriptPort { get }
    var worldState: any WorldStateStorePort { get }
}

final class PlayerFeeding {
    /// The event of the feed clip that ends a vampire feed.
    static let endEvent = "VampireFeedEnd"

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
        feed = Feed(kind: kind, target: target, wasFighting: isFighting)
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
        case .feeding: break
        case .over:
            if feed.kind == .vampire {
                reportAssault(on: feed.target)
            }
            stop()
        }
    }

    func handle(event: String, from actor: ReferenceKey) {
        guard
            actor == .player, feed?.phase == .feeding,
            event.caseInsensitiveCompare(Self.endEvent) == .orderedSame
        else { return }
        feed?.phase = .over
    }

    /// Hands the player back to the controls and to the view from before the feed.
    func stop() {
        guard let ended = feed else { return }
        feed = nil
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

    private func sheatheThenPlay(_ feed: Feed) {
        if let melee = game.combat.melee, melee.state.drawState != .sheathed {
            if melee.state.drawState == .drawn {
                melee.setWeaponDrawn(false)
            }
            return
        }
        guard play(feed.kind, by: .player, on: feed.target) else {
            stop()
            return
        }
        self.feed?.phase = feed.kind == .vampire ? .feeding : .over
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

    private func reportAssault(on victim: ReferenceKey) {
        guard game.perception.runtime?.observersDetecting(.player).isEmpty == false else { return }
        game.crime.reportVampireFeed(on: victim)
    }
}
