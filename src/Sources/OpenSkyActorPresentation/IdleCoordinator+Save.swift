// What a save keeps of the idles: the idle each actor plays and its target. A load
// plays it again on the actor (docs/skyrim/animation/idle-runtime.md#what-a-save-keeps).

public import OpenSkyFormatsESM
import OpenSkyGameData
public import OpenSkyWorldInterface

extension IdleCoordinator {
    /// The idle each actor plays or loads now, and those a save kept for an actor
    /// that is not loaded yet.
    public func savedIdlePlays() -> [ReferenceKey: SavedIdlePlay] {
        var saved = savedPlays
        for (key, session) in sessions where session.playing != nil || session.waiting != nil {
            if let play = session.savedPlay {
                saved[key] = play
            }
        }
        for pair in pairs {
            if let idle = pair.idleID {
                saved[pair.lead] = SavedIdlePlay(idle: idle, target: pair.partner)
            }
        }
        return saved
    }

    /// Takes the idles a save kept. Each plays once its actor is loaded.
    public func restoreIdlePlays(_ saved: [ReferenceKey: SavedIdlePlay]) {
        endOldIdles()
        savedPlays = saved
        markerClaims.forgetActors()
    }

    /// The graphs of the old session are gone, so its idles and pairs end without an event.
    private func endOldIdles() {
        for pair in pairs {
            world?.holdSynchronizedClips(false, of: pair.lead)
            world?.holdSynchronizedClips(false, of: pair.partner)
        }
        pairs = []
        for actor in sessions.keys.sorted() where actor != .player {
            startAnew(actor)
        }
        sessions = [:]
    }

    /// Plays each saved idle as a new one, with its conditions tested again. The player has no
    /// playback; any other actor waits for its 3D.
    func replaySavedPlays(actors: [ReferenceKey: IdleActorPresence]) {
        guard !savedPlays.isEmpty else { return }
        for key in savedPlays.keys.sorted() {
            let loaded = actors[key].map { !$0.isDead && actorPlayback(key) != nil } ?? false
            guard key == .player || loaded, let play = savedPlays[key] else { continue }
            let pair = pairedEvent(of: play).map { pairReplay($0, of: play, by: key, actors) }
            guard pair != .waits else { continue }
            savedPlays[key] = nil
            if pair != .refused {
                fireIdle(play.idle, on: key, target: play.target, ignoringConditions: false)
            }
        }
    }

    private enum PairReplay {
        case plays, waits, refused
    }

    private func pairedEvent(of play: SavedIdlePlay) -> String? {
        store?.idles.record(play.idle)?.record.animationEvent
            .flatMap { PairedAnimationCore.isPaired(event: $0) ? $0 : nil }
    }

    /// The partner of a saved pair must be loaded and alive and have its half of the clip.
    private func pairReplay(
        _ event: String, of play: SavedIdlePlay, by lead: ReferenceKey,
        _ actors: [ReferenceKey: IdleActorPresence]
    ) -> PairReplay {
        guard let world, let partner = play.target, partner != lead else { return .refused }
        guard let presence = actors[partner] else {
            return world.isIdleWorldCovered ? .waits : .refused
        }
        if world.isGraphStarting(lead) || world.isGraphStarting(partner) {
            return .waits
        }
        let half = world.pairedHalf(
            onEvent: PairedAnimationCore.partnerEvent(of: event), of: partner
        )
        return presence.isDead || half == nil ? .refused : .plays
    }
}
