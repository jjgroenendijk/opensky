import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyConditions
import OpenSkyCrime
public import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMenusInterface
import OpenSkyQuests
import OpenSkyQuestsInterface
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState

/// What `StorySceneCastAdapter` reads from the session.
@MainActor
public protocol StorySceneCastHost: AnyObject, SendableMetatype {
    var aiWorld: any AIWorldPort { get }
    var combat: any CombatPort { get }
    var dialogue: any DialoguePort { get }
    var magic: any MagicPort { get }
    var packages: any PackagePort { get }
    var scripts: any ScriptPort { get }
    var worldState: any WorldStateStorePort { get }
    var scenes: any ScenePort { get }
    var storyManager: any StoryManagerPort { get }
    var effectsWorld: any EffectsWorldPort { get }
}

/// Part of `StoryWorldAdapter`, over its own narrow host.
public struct StorySceneCastAdapter {
    public let game: any StorySceneCastHost
    public let state: StoryPartState
}

extension StorySceneCastAdapter {
    var sceneFragments: (any SceneFragmentDispatching)? {
        game.scripts.bridge?.sceneFragments
    }

    public var sceneSeconds: Double {
        state.sceneSeconds
    }

    public func runScenePackages(
        _ packages: [FormID], actor: ReferenceKey, owner: ScenePackageOwner
    ) -> ScenePackageState {
        let override = PackageOverride(
            packages: packages,
            owner: PackageOverrideOwner(source: owner.scene, slot: owner.action),
            aliasQuest: game.scenes.catalog.scene(owner.scene)?.quest
        )
        return game.packages.runOverride(override, actor: actor) == .done ? .done : .running
    }

    public func scenePackagesWereReplaced(
        actor: ReferenceKey, owner: ScenePackageOwner
    ) -> Bool {
        game.packages.isOverrideReplaced(
            owner: PackageOverrideOwner(source: owner.scene, slot: owner.action), actor: actor
        )
    }

    public func releaseScenePackages(actor: ReferenceKey, owner: ScenePackageOwner) {
        game.packages.clearOverride(
            owner: PackageOverrideOwner(source: owner.scene, slot: owner.action), actor: actor
        )
    }

    public func sceneActorStatus(_ actor: ReferenceKey) -> SceneActorStatus {
        var status = bodyStatus(of: actor)
        if status.isEmpty, (game.combat.loop?.activity(of: actor) ?? .notFighting) != .notFighting {
            status.insert(.inCombat)
        }
        if
            actor != .player, let entry = state.persistentReferences?[actor],
            entry.placedActor == nil
        {
            status.insert(.notAnActor)
        }
        if game.dialogue.conversationSpeaker == actor {
            status.insert(.inPlayerDialogue)
        }
        let social = game.storyManager.social
        if social.isWatchingCombat(actor) {
            status.insert(.observingCombat)
        }
        if social.approachingSpeakers.contains(actor) {
            status.insert(.walkingToPartner)
        }
        let flags = game.packages.runtime?.currentPackage(for: actor)?
            .package.general.interruptFlags
        if
            Self.forbidsTalk(
                flags: flags, sandboxAllows: game.packages.allowsSandboxConversation(actor)
            )
        {
            status.insert(.talkForbidden)
        }
        return status
    }

    /// Dead, raised from the dead, or disabled.
    private func bodyStatus(of actor: ReferenceKey) -> SceneActorStatus {
        if
            game.worldState.component(ActorDeathState.self, for: actor)?.isDead == true
            || game.magic.reanimatedActors.contains(actor)
        {
            return .dead
        }
        return isDisabled(actor) ? .disabled : []
    }

    /// Disabled or deleted, by a script or from the start.
    private func isDisabled(_ actor: ReferenceKey) -> Bool {
        if game.worldState.component(ReferenceDeletionState.self, for: actor)?.isDeleted == true {
            return true
        }
        if let enabled = game.worldState.component(ReferenceEnableState.self, for: actor) {
            return !enabled.isEnabled
        }
        return state.persistentReferences?[actor]?.placedActor?.isInitiallyDisabled == true
    }

    /// True for a running package without interrupt flag 0x02, unless its sandbox allows
    /// conversation. An actor with no package is not held back.
    static func forbidsTalk(flags: UInt16?, sandboxAllows: Bool) -> Bool {
        guard let flags, !sandboxAllows else { return false }
        return flags & SocialActor.conversationFlag == 0
    }

    public func currentPackage(of actor: ReferenceKey) -> FormID? {
        game.packages.runtime?.currentPackage(for: actor)?.package.formID
    }

    public func conversationPartnersMeet(_ speaker: ReferenceKey, _ partner: ReferenceKey) -> Bool {
        // The speaker walks, or the partner when the speaker's AI is off.
        let (walker, waiting) = game.aiWorld.isAIDisabled(speaker)
            ? (partner, speaker) : (speaker, partner)
        return game.storyManager.social.meetForScene(
            speaker: walker, partner: waiting, now: sceneSeconds
        )
    }

    public func stopQuest(_ quest: FormID) {
        guard
            let runtime = (game.scripts.bridge?.questRuntime as? QuestRuntime),
            let key = runtime.quests.key(for: quest) else { return }
        attempt { try game.scripts.bridge?.stopQuest(for: key) }
    }
}

extension StorySceneCastAdapter {
    /// A race of the size Extra Large (docs/skyrim/animation/head-tracking.md#the-default-target).
    func isLargeCreature(_ actor: ReferenceKey) -> Bool {
        game.effectsWorld.race(of: actor)?.details.properties?.size
            == SocialLimits.largeCreatureRaceSize
    }
}
