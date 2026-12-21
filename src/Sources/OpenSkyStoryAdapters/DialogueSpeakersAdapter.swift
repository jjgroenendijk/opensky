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
    var menuWorld: any MenuWorldPort { get }
    func animatedPose(for key: ReferenceKey) -> [String: float4x4]?
    var factions: any FactionPort { get }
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
}

extension DialogueSpeakersAdapter {
    /// Hostile actors are left out, and so are actors `ray` cannot reach and actors the
    /// player may not talk to. A dead actor stays, to be searched. An actor with no passing
    /// topic still opens an empty menu, so the condition trace can explain why.
    public func talkCandidates(along ray: InteractionRay) -> [TalkCandidate] {
        let streamer = game.streamer
        return game.actorWorld.combatActors().compactMap { observation in
            // The reach test comes first: the mount prompt runs perk entry points, and only
            // actors near the ray need it.
            guard TalkTargetPicker.mayReach(observation.feet, along: ray) else { return nil }
            let mountLabel = observation.isDead ? nil
                : game.mountWorld.promptLabel(for: observation.key)
            guard
                observation.isDead || mayTalk(to: observation.key, mountLabel: mountLabel),
                observation.isDead || mountLabel != nil
                || !game.mountWorld.hidesPrompt(for: observation.key),
                let entry = streamer.referenceEntry(key: observation.key),
                let actor = entry.placedActor
            else {
                return nil
            }
            var candidate = TalkCandidate(
                key: observation.key,
                reference: entry.formID,
                base: actor.base,
                feet: observation.feet,
                name: speakerName(entry: entry, fallback: observation.name),
                actionLabel: mountLabel
            )
            candidate.isDead = observation.isDead
            candidate.bodyParts = longBodyParts(of: observation)
            candidate.opensPockets = !observation.isDead
                && activationRule(observation.key).opensPockets
            return candidate
        }
    }

    /// A long body, such as a horse's, from its skeleton's bound; empty for an upright one.
    private func longBodyParts(of observation: CombatActorObservation) -> [TalkBodyPart] {
        guard
            let halfExtents = game.streamer.npcBodyHalfExtents?(observation.key),
            let shape = LongBodyShape(halfExtents: halfExtents, scale: observation.scale)
        else { return [] }
        return TalkBodyPart.parts(of: shape, feet: observation.feet, yaw: observation.yaw)
    }

    private func mayTalk(to actor: ReferenceKey, mountLabel: String?) -> Bool {
        game.factions.hostility(of: actor) != .hostile
            && (mountLabel != nil || activationRule(actor).offersPrompt)
    }

    /// How the player may use `actor` now.
    public func activationRule(_ actor: ReferenceKey) -> TalkActivationRule {
        TalkActivationRule(
            isPlayerSneaking: game.player.isSneaking,
            isTeammate: game.scripts.bridge?.scriptedState(of: actor)
                .flag(ScriptedStateName.playerTeammate) == true,
            raceAllowsPickpocket: game.effectsWorld.race(of: actor)?.flags
                .contains(.allowsPickpocket) ?? true,
            mayTalk: allowsPlayerDialogue(actor)
        )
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

    /// The voice type of each loaded actor, for `GetIsVoiceType` and voice file paths.
    public func residentVoiceTypes() -> [ReferenceKey: FormID] {
        VoiceTypes(owner: self).residentVoiceTypes()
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
    /// The voice type each resident actor speaks with.
    struct VoiceTypes {
        let owner: DialogueSpeakersAdapter
    }
}

extension DialogueSpeakersAdapter.VoiceTypes {
    /// The voice type of each loaded actor, for `GetIsVoiceType` and voice file paths.
    func residentVoiceTypes() -> [ReferenceKey: FormID] {
        let entries = owner.game.streamer.residentActorEntries()
        guard let resolver = owner.game.worldRecords?.actorValueBaselines?.resolver
        else { return [:] }
        let records = ActorIdentityRecords(resolver: resolver)
        var voices: [ReferenceKey: FormID] = [:]
        for entry in entries {
            guard let base = entry.placedActor?.base else { continue }
            let roll = owner.game.worldState.leveledRoll(
                of: entry.key, base: base, with: records.templates.leveling
            )
            let key = LeveledActorRollKey(base: base, roll: roll)
            let voice = owner.voiceTypes.byRoll[key] ?? records.voiceType(ofBase: base, roll: roll)
            owner.voiceTypes.byRoll[key] = voice
            voices[entry.key] = voice
        }
        // The player's voice comes from the Default Objects, never from its race.
        if let isFemale = owner.game.menuWorld.playerIdentity?.isFemale {
            voices[.player] = owner.game.combat.items?.playerVoices.voiceType(isFemale: isFemale)
        }
        return voices
    }
}
