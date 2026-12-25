// The nearest fit NPC reacts to what the player just did: an idle first, then a line.
// See docs/skyrim/dialogue/player-comments.md.

import OpenSkyActorPresentation
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import simd

extension StoryAmbientTalkAdapter {
    /// From this many units a second an NPC is stopped before its reaction idle.
    private static let walkingSpeed: Float = 5

    /// The player's acts that make the NPC pick a reaction idle.
    static let reactionActions: [PlayerAct: ReactionPlayerAction] = [
        .swing: .swing, .projectileSpell: .projectileSpell, .shot: .bowShot
    ]

    /// At most one NPC comments on the newest act. A swing gets one try once the shared wait is
    /// over, and any other act is tried again while it is in the list.
    func commentOnActs() {
        let now = sceneCast.sceneSeconds
        endStands()
        guard let act = state.playerActs.newest(now: now), isDue(act.act, now: now) else {
            return
        }
        if act.act == .swing {
            state.playerActs.remove(.swing)
        }
        if let speaker = act.act == .zoom ? aimedAt() : commenter(on: act) {
            comment(on: act.act, by: speaker, now: now)
        }
    }

    /// An aim at an NPC does not wait for the shared time.
    private func isDue(_ act: PlayerAct, now: Double) -> Bool {
        act == .zoom || game.dialogue.isSharedReady(act.line, now: now)
    }

    private func comment(on act: PlayerAct, by speaker: ReferenceKey, now: Double) {
        let walks = isWalking(speaker)
        let hasStopped = playReaction(to: act, by: speaker, isWalking: walks)
        let said = game.dialogue.commentOnPlayer(act.line, speaker: speaker, now: now)
        if let said {
            sayAmbient(said)
        }
        if let said, stands(speaker, for: said, isWalking: walks) {
            state.commenters.insert(speaker)
            sceneLines.game.dialogueWorld.run(
                [.stopActor(speaker)] + game.dialogue.standWithPlayer(speaker)
            )
        } else if hasStopped {
            sceneLines.game.dialogueWorld.run([.resumePackage(speaker)])
        }
    }

    private func commenter(on entry: PlayerActs.Entry) -> ReferenceKey? {
        guard let player = game.gameSession?.walkController.feetPosition else { return nil }
        if entry.act.needsCrosshair, entry.object.map(acts.isUnderCrosshair) != true {
            return nil
        }
        let owned = entry.act.needsOwner ? entry.object : nil
        let actors = Dictionary(
            game.actorWorld.combatActors().map { ($0.key, $0) }
        ) { first, _ in first }
        return PlayerCommentRule.commenter(
            among: actors.mapValues { simd_distance($0.feet, player) }
        ) { key in
            guard acts.mayUse(owned, key) else {
                return PlayerCommentWitness()
            }
            return witnesses.witness(key, isDead: actors[key]?.isDead ?? true)
        }
    }

    /// The actor the zoomed bow points at, when it minds that.
    private func aimedAt() -> ReferenceKey? {
        guard
            let session = game.gameSession,
            let actor = acts.actorUnderCrosshair(
                within: PlayerCommentRule.aimDistance + simd_distance(
                    session.freeFlyCamera.position, session.walkController.feetPosition
                )
            ),
            let body = game.actorWorld.combatActor(key: actor)
        else { return nil }
        let distance = simd_distance(body.feet, session.walkController.feetPosition)
        let minds = PlayerCommentRule.mindsAim(distance: distance) {
            witnesses.witness(actor, isDead: body.isDead)
        }
        return minds ? actor : nil
    }

    /// The idle needs a line of sight and a package from data, which the line does not. A walker
    /// stops for it.
    /// - Returns: whether it stopped a walker.
    private func playReaction(
        to act: PlayerAct, by actor: ReferenceKey, isWalking: Bool
    ) -> Bool {
        guard
            let action = Self.reactionActions[act], !witnesses.runsEnginePackage(actor),
            game.perception.runtime?.state(observer: actor, target: .player)
                .hasLineOfSight == true
        else { return false }
        if isWalking {
            sceneLines.game.dialogueWorld.run([.stopActor(actor)])
        }
        game.idleWorld.idles.react(to: ReactionMomentResolution(actor: actor, action: action))
        return isWalking
    }

    private func isWalking(_ actor: ReferenceKey) -> Bool {
        (game.streamer.npcMovement.pathAhead(of: actor)?.speed ?? 0) >= Self.walkingSpeed
    }
}

extension StoryAmbientTalkAdapter {
    /// A free NPC that does not sit stays with the player until its line ends. A walker goes on
    /// when the line allows it.
    private func stands(
        _ speaker: ReferenceKey, for line: AmbientLine, isWalking: Bool
    ) -> Bool {
        let info = game.dialogue.runtime?.dialogue.info(line.info)
        let goesOn = isWalking && info?.flags.contains(.canMoveWhileGreeting) == true
        return !goesOn && !game.scenes.actorsInScenes().contains(speaker)
            && !game.storyManager.social.isWatchingCombat(speaker)
            && sceneLines.game.idles.furnitureResolution.uses[speaker] == nil
    }

    /// Lets go of each NPC whose comment is over.
    private func endStands() {
        let ended = state.commenters.filter { speaker in
            !sceneLines.game.audio.isSpeaking(speaker)
                && !state.outsideLines.lines.values.contains { $0.speaker == speaker }
        }
        state.commenters.subtract(ended)
        for speaker in ended.sorted() {
            sceneLines.game.dialogueWorld.run(game.dialogue.endStay(of: speaker))
        }
    }
}
