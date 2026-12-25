// What decides whether an NPC may comment on the player's acts.
// See docs/skyrim/dialogue/player-comments.md.

import OpenSkyActorPresentation
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogueInterface
import OpenSkyFormatsESM
import OpenSkyMagicInterface
import OpenSkyPerceptionInterface
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface

/// What `StoryCommentWitnessAdapter` reads from the session.
@MainActor
public protocol StoryCommentWitnessHost: AnyObject, SendableMetatype {
    var combat: any CombatPort { get }
    var crime: any CrimePort { get }
    var furniture: any FurniturePort { get }
    var magic: any MagicPort { get }
    var packages: any PackagePort { get }
    var perception: any PerceptionPort { get }
    var ragdoll: any RagdollPort { get }
    var scripts: any ScriptPort { get }
}

/// Part of `StoryWorldAdapter`, over its own narrow host.
public struct StoryCommentWitnessAdapter {
    public let game: any StoryCommentWitnessHost
    public let sceneLines: StorySceneLinesAdapter
}

extension StoryCommentWitnessAdapter {
    /// `PKDT` interrupt flag 0x10: the package allows a reaction to the player's acts.
    static let playerReactionFlag: UInt16 = 0x10

    /// A package that the engine made and put over the chosen one stops the reaction idle.
    func runsEnginePackage(_ actor: ReferenceKey) -> Bool {
        game.packages.runsEnginePackage(actor) || game.furniture.isLeavingSeat(actor)
            || game.crime.isPursuing(actor)
    }

    func witness(_ actor: ReferenceKey, isDead: Bool) -> PlayerCommentWitness {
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
        witness.isHelpless = scripted?.flag(ScriptedStateName.unconscious) == true
            || game.ragdoll.knockdowns.isKnockedDown(actor)
            || game.ragdoll.isDownedEssential(actor)
            || game.magic.archetypeActions.influence(of: actor).isParalysed
        witness.packageAllowsReaction = flags & Self.playerReactionFlag != 0
        return witness
    }
}
