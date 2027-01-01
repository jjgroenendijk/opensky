import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPhysics
public import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
public import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

/// What `DialogueSpeakersAdapter` reads from the session.
@MainActor
public protocol DialogueSpeakersHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var magic: any MagicPort { get }
    var menuWorld: any MenuWorldPort { get }
    func animatedPose(for key: ReferenceKey) -> [String: float4x4]?
    var mountWorld: any MountWorldPort { get }
    var player: any PlayerPort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var worldRecords: (any WorldRecordsPort)? { get }
    var worldState: any WorldStateStorePort { get }
}

/// Part of `DialogueWorldAdapter`, over its own narrow host.
public struct DialogueSpeakersAdapter {
    public let game: any DialogueSpeakersHost
    public let voiceTypes: DialogueVoiceTypeCache
    let bodies: DialogueBodiesAdapter
}

extension DialogueSpeakersAdapter {
    /// Every actor `ray` can reach, because the pick stops at each of them, a hostile one
    /// too. Only the player's own mount is left out. An actor with no passing topic still
    /// opens an empty menu, so the condition trace can explain why.
    public func talkCandidates(along ray: InteractionRay) -> [TalkCandidate] {
        game.actorWorld.combatActors().compactMap { observation in
            // The reach test comes first: the mount prompt runs perk entry points, and only
            // actors near the ray need it.
            guard
                bodies.mayPick(observation, along: ray), var candidate = candidate(observation)
            else { return nil }
            let race = game.effectsWorld.race(of: observation.key)
            bodies.fill(&candidate, from: observation, race: race, along: ray)
            return candidate
        }
    }

    /// The resident `actor` as the target of a script's use, without the shapes a ray needs.
    public func talkCandidate(_ actor: ReferenceKey) -> TalkCandidate? {
        game.actorWorld.combatActors().first { $0.key == actor }.flatMap(candidate)
    }

    private func candidate(_ observation: CombatActorObservation) -> TalkCandidate? {
        guard
            observation.key != game.mountWorld.riddenMount,
            let entry = game.streamer.referenceEntry(key: observation.key),
            let actor = entry.placedActor
        else { return nil }
        let mountLabel = observation.isDead ? nil
            : game.mountWorld.promptLabel(for: observation.key)
        var candidate = TalkCandidate(
            key: observation.key,
            reference: entry.formID,
            base: actor.base,
            feet: observation.feet,
            name: speakerName(entry: entry, fallback: observation.name),
            actionLabel: mountLabel
        )
        candidate.isDead = observation.isDead
        candidate.isRefused = bodies.refusesUse(of: observation.key)
        candidate.isExtraLarge = game.effectsWorld.race(of: observation.key)?.details.properties?
            .size == SocialLimits.largeCreatureRaceSize
        guard !observation.isDead else { return candidate }
        let rule = activationRule(observation.key)
        candidate.opensPockets = rule.opensPockets
        candidate.hidesPrompt = mountLabel == nil
            && (!rule.offersPrompt || game.mountWorld.hidesPrompt(for: observation.key))
        candidate.fightsPlayer = refusesTalkInFight(observation.key)
        if mountLabel == nil {
            candidate.fixedPrompt = commandedText(observation.key, name: candidate.name)
        }
        return candidate
    }

    /// How the player may use `actor` now.
    public func activationRule(_ actor: ReferenceKey) -> TalkActivationRule {
        TalkActivationRule(
            isPlayerSneaking: game.player.isSneaking,
            followsPlayer: game.scripts.bridge?.scriptedState(of: actor)
                .flag(ScriptedStateName.playerTeammate) == true
                || game.magic.commanded.contains { $0.actor == actor && $0.caster == .player },
            raceAllowsPickpocket: game.effectsWorld.race(of: actor)?.flags
                .contains(.allowsPickpocket) ?? true,
            mayTalk: allowsPlayerDialogue(actor)
        )
    }

    /// An actor that fights the player has no prompt, unless a script allowed its bleedout
    /// dialogue (docs/skyrim/ui/hud.md#the-activate-prompt).
    private func refusesTalkInFight(_ actor: ReferenceKey) -> Bool {
        guard game.combat.loop?.targets[actor] == .player else { return false }
        return game.scripts.bridge?.scriptedState(of: actor)
            .flag(ScriptedStateName.bleedoutDialogue) != true
    }

    /// "Owner's Name" for a summoned or reanimated actor.
    private func commandedText(_ actor: ReferenceKey, name: String) -> String? {
        guard let commander = game.magic.commanded.first(where: { $0.actor == actor })?.caster
        else { return nil }
        let owner = commander == .player
            ? game.worldState.component(PlayerIdentityState.self, for: .player)?.name
            : game.streamer.referenceEntry(key: commander).map {
                speakerName(entry: $0, fallback: "")
            }
        return "\(owner ?? "")'s \(name)"
    }

    /// `Actor.AllowPCDialogue` wins; without it, the race's `DATA` flag `0x200000` decides.
    func allowsPlayerDialogue(_ actor: ReferenceKey) -> Bool {
        if
            let scripted = game.scripts.bridge?.scriptedState(of: actor)
                .flag(ScriptedStateName.pcDialogue)
        {
            return scripted
        }
        return game.effectsWorld.race(of: actor)?.flags.contains(.allowsPlayerDialogue) ?? true
    }

    private func speakerName(entry: RuntimeReferenceEntry, fallback: String) -> String {
        if let name = game.streamer.interactionName(reference: entry.formID), !name.isEmpty {
            return game.actorWorld.questDisplayName(of: entry.key, baseName: name) ?? name
        }
        return fallback.isEmpty ? entry.key.description : fallback
    }

    /// The same resolved name the crosshair prompt uses, so the prompt and the
    /// menu header agree.
    public func speakerLabel(for speaker: ReferenceKey) -> String {
        guard let entry = game.streamer.referenceEntry(key: speaker) else {
            return speaker.description
        }
        if let name = game.streamer.interactionName(reference: entry.formID), !name.isEmpty {
            return game.actorWorld.questDisplayName(of: speaker, baseName: name) ?? name
        }
        return entry.placedActor.flatMap { game.actorWorld.displayName(of: speaker, base: $0.base) }
            ?? speaker.description
    }

    /// The voice type of an actor, for `GetIsVoiceType`.
    public func voiceType(of actor: ReferenceKey) -> FormID? {
        VoiceTypes(owner: self).voiceType(of: actor)
    }

    /// The posed `NPC Head [Head]` bone, or the capsule eye height when the
    /// actor has no rig.
    public func headPosition(of actor: ReferenceKey) -> SIMD3<Float>? {
        let streamer = game.streamer
        guard
            let entry = streamer.referenceEntry(key: actor),
            let placed = entry.placedActor
        else { return nil }
        let override = streamer.npcTransform(for: actor)
        let feet = override?.position ?? placed.placement.position
        guard
            let pose = game.animatedPose(for: actor),
            let head = pose[DialogueCamera.headBoneName]
        else {
            return feet + SIMD3<Float>(0, 0, PlayerCapsule.standard.eyeHeight)
        }
        let actorToWorld = MatrixMath.actorPlacement(
            position: feet,
            rotation: override?.drawnRotation ?? placed.placement.rotation,
            scale: override?.scale ?? placed.scale
        )
        let world = actorToWorld * head
        return SIMD3(world.columns.3.x, world.columns.3.y, world.columns.3.z)
    }
}

extension DialogueSpeakersAdapter {
    /// The voice type each actor speaks with.
    struct VoiceTypes {
        let owner: DialogueSpeakersAdapter
    }
}

extension DialogueSpeakersAdapter.VoiceTypes {
    /// The default object for the sex, else the voice of the race. Never the `VTCK` of its
    /// own record (docs/skyrim/formats/actors.md#other-race-fields-in-the-game).
    private func playersVoice() -> FormID? {
        guard let identity = owner.game.menuWorld.playerIdentity else { return nil }
        if
            let voice = owner.game.combat.items?.playerVoices
                .voiceType(isFemale: identity.isFemale)
        {
            return voice
        }
        return owner.game.worldRecords?.actorValueBaselines?.resolver.flatMap {
            ActorIdentityRecords(resolver: $0)
                .voiceType(ofRace: identity.race, isFemale: identity.isFemale)
        }
    }

    func voiceType(of actor: ReferenceKey) -> FormID? {
        if actor == .player {
            return playersVoice()
        }
        let streamer = owner.game.streamer
        let entry = streamer.referenceEntry(key: actor)
            ?? streamer.pluginPlacement(of: actor)?.entry
        if let activator = entry?.placedReference?.base {
            return streamer.placedRecords?.voiceType(ofActivator: activator)
        }
        guard
            let base = entry?.placedActor?.base,
            let resolver = owner.game.worldRecords?.actorValueBaselines?.resolver
        else { return nil }
        let records = ActorIdentityRecords(resolver: resolver)
        let roll = owner.game.worldState.leveledRoll(
            of: actor, base: base, with: records.templates.leveling
        )
        let key = LeveledActorRollKey(base: base, roll: roll)
        let voice = owner.voiceTypes.byRoll[key] ?? records.voiceType(ofBase: base, roll: roll)
        owner.voiceTypes.byRoll[key] = voice
        return voice
    }
}
