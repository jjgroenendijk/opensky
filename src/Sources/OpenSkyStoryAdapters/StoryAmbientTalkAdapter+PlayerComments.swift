// The nearest fit NPC reacts to what the player just did: an idle first, then a line.
// See docs/skyrim/dialogue/player-comments.md.

import OpenSkyActorPresentation
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
public import OpenSkyDialogueInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyPerceptionInterface
import OpenSkyPlayer
import OpenSkyScriptingInterface
import OpenSkySessionInterface
import OpenSkyWorldInterface
import simd

extension StoryAmbientTalkAdapter {
    /// `PKDT` interrupt flag 0x10: the package allows a reaction to the player's acts.
    static let playerReactionFlag: UInt16 = 0x10

    /// The player's acts that make the NPC pick a reaction idle, by their line subtype.
    static let reactionActions: [FourCC: ReactionPlayerAction] = [
        "SWMW": .swing, "PCPS": .projectileSpell, "FIWE": .bowShot
    ]

    /// One NPC near the player reacts to `line`, such as a shout or a bow shot. An act in a
    /// fight of the player counts for nothing.
    public func commentOnPlayer(_ line: NPCSpeechLine) {
        let now = sceneCast.sceneSeconds
        guard
            game.dialogue.isSharedReady(line, now: now),
            game.combat.loop?.isPlayerInCombat != true,
            let player = game.gameSession?.walkController.feetPosition
        else { return }
        let actors = Dictionary(
            game.actorWorld.combatActors().map { ($0.key, $0) }
        ) { first, _ in first }
        let speaker = PlayerCommentRule.commenter(
            among: actors.mapValues { simd_distance($0.feet, player) }
        ) { key in
            commentWitness(key, isDead: actors[key]?.isDead ?? true)
        }
        guard let speaker else { return }
        playReaction(to: line, by: speaker)
        if let said = game.dialogue.commentOnPlayer(line, speaker: speaker, now: now) {
            sayAmbient(said)
        }
    }

    private func commentWitness(_ actor: ReferenceKey, isDead: Bool) -> PlayerCommentWitness {
        let scripted = game.scripts.bridge?.scriptedState(of: actor)
        let flags = game.packages.runtime?.currentPackage(for: actor)?
            .package.general.interruptFlags ?? 0
        var witness = PlayerCommentWitness()
        witness.isDead = isDead
        witness.isFighting = game.combat.loop?.phase(of: actor)?.isEngaged ?? false
        witness.isAsleep = sceneLines.game.idles.furnitureResolution.isAsleep(actor)
        witness.detectsPlayer = game.perception.runtime?
            .state(observer: actor, target: .player).state == .detected
        witness.isTeammate = scripted?.flag(ScriptedStateName.playerTeammate) == true
        witness.awaitsOrder = scripted?.flag(ScriptedStateName.doingFavor) == true
        witness.isTalking = sceneLines.game.audio.isSpeaking(actor)
        witness.packageAllowsReaction = flags & Self.playerReactionFlag != 0
        return witness
    }

    /// The idle needs a line of sight, which the line does not.
    private func playReaction(to line: NPCSpeechLine, by actor: ReferenceKey) {
        guard
            case let .playerAction(subtype) = line, let action = Self.reactionActions[subtype],
            game.perception.runtime?.state(observer: actor, target: .player)
                .hasLineOfSight == true
        else { return }
        game.idleWorld.idles.react(to: ReactionMomentResolution(actor: actor, action: action))
    }
}
