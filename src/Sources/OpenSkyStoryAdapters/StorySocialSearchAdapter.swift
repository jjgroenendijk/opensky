import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogue
import OpenSkyDialogueInterface
public import OpenSkyFormatsESM
import OpenSkyPhysics
import OpenSkyPlayer
public import OpenSkyQuests
public import OpenSkyQuestsInterface
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `StorySocialSearchAdapter` reads from the session.
@MainActor
public protocol StorySocialSearchHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var aiWorld: any AIWorldPort { get }
    var combat: any CombatPort { get }
    var dialogue: any DialoguePort { get }
    var furniture: any FurniturePort { get }
    var gameSession: (any GameSessionPort)? { get }
    var packages: any PackagePort { get }
    var scripts: any ScriptPort { get }
    var streamer: any CellStreamerPort { get }
    var worldState: any WorldStateStorePort { get }
    var scenes: any ScenePort { get }
    var dialogueWorld: any DialogueWorldPort { get }
}

/// Part of `StoryWorldAdapter`, over its own narrow host.
public struct StorySocialSearchAdapter {
    public let game: any StorySocialSearchHost
    public let sceneCast: StorySceneCastAdapter
    public let detection: StoryPlayerDetectionAdapter
}

extension StorySocialSearchAdapter {
    var questReferences: QuestReferences {
        QuestReferences(game: game)
    }

    /// Nil while no cell is loaded.
    public func questReferenceSearch() -> QuestReferenceSearch? {
        questReferences.questReferenceSearch()
    }

    public func createQuestReference(_ creation: QuestAliasCreation) -> ReferenceKey? {
        questReferences.createQuestReference(creation)
    }

    /// The quest reference search and spawn, which read the streamer and the world state.
    struct QuestReferences {
        let game: any StorySocialSearchHost
    }
}

extension StorySocialSearchAdapter.QuestReferences {
    func questReferenceSearch() -> QuestReferenceSearch? {
        let streamer = game.streamer
        let references = streamer.residentReferenceIndex()
        let store = game.worldState
        let enable = EnableParentResolver(
            delta: { store.delta(for: $0) },
            parent: { [weak streamer] in streamer?.referenceEntry(formID: $0) }
        )
        var context = game.dialogueWorld.conditionContext()
        context.references = references
        let feet = game.gameSession.map { gameSession in
            gameSession.movementMode.isPlayerControlled
                ? gameSession.walkController.feetPosition : gameSession.freeFlyCamera.position
        }
        return QuestReferenceSearch(
            references: references,
            origin: feet,
            context: context.using(ConditionFunctionRegistry.standard),
            dead: Set(game.actorWorld.combatActors().filter(\.isDead).map(\.key))
        ) { key in
            references[key].map { !enable.isEnabled($0) } ?? false
        }
    }

    /// A new reference where the anchor of `creation` stands, loaded or not. It is a spawn,
    /// so the save keeps it and a cell build places it like a dropped item or an actor.
    func createQuestReference(_ creation: QuestAliasCreation) -> ReferenceKey? {
        guard
            let bridge = game.scripts.bridge,
            let base = bridge.referenceKey(forFormID: creation.base),
            let key = bridge.spawnReference(of: base, at: creation.anchor)
        else { return nil }
        let store = game.worldState
        if
            let level = creation.levelModifier,
            var spawn = store.component(ReferenceSpawnState.self, for: key)
        {
            spawn.levelModifier = level
            store.set(spawn, for: key, in: spawn.location)
        }
        return key
    }
}

extension StorySocialSearchAdapter {
    public func socialFrame(partners: [ReferenceKey]) -> SocialFrame? {
        let inScenes = game.scenes.actorsInScenes()
        let combat = game.combat.loop
        let seats = game.furniture.occupancies
        let seatChangers = detection.seatChangers()
        let actors = game.actorWorld.combatActors().map { actor in
            var flags = game.packages.runtime?.currentPackage(for: actor.key)?
                .package.general.interruptFlags
            if flags != nil, game.packages.allowsSandboxConversation(actor.key) {
                flags = (flags ?? 0) | SocialActor.conversationFlag
            }
            var social = SocialActor(
                key: actor.key,
                feet: actor.feet,
                interruptFlags: flags,
                isDead: actor.isDead,
                isInScene: inScenes.contains(actor.key),
                isInCombat: (combat?.activity(of: actor.key) ?? .notFighting) != .notFighting,
                combatTarget: combat?.combatTarget(of: actor.key)
            )
            social.hasAshPile = actor.isDead && game.scripts.bridge?.scriptedState(of: actor.key)
                .form(ScriptedStateName.ashPile) != nil
            social.heading = game.streamer.npcTransform(for: actor.key)?.placement.rotation.z ?? 0
            social.isMoving = game.streamer.isActorWalking(actor.key)
            social.posture = Self.posture(of: seats[actor.key])
            social.isChangingSeat = seatChangers.contains(actor.key)
            let source = game.packages.runtime?.source(for: actor.key)
            social.runsOwnWatch = source == .situation(.spectator)
            social.runsOwnBodyVisit = source == .situation(.observeDeadBody)
            social.startsDead = actor.isDead
                && game.streamer.referenceEntry(key: actor.key)?.placedActor?.startsDead == true
            social.fightsRanged = combat?.fightsRanged(actor.key) ?? false
            social.isLargeCreature = sceneCast.isLargeCreature(actor.key)
            (social.vehicle, social.mount) = detection.seat(of: actor.key)
            social.talkPlace = game.packages.sandboxPlace(of: actor.key).map {
                SocialTalkPlace(
                    center: $0.point, radius: Float($0.radius),
                    minimumFlatReach: Self.minimumTalkReach(of: $0.reference?.kind)
                )
            }
            return social
        }
        var frame = SocialFrame(
            actors: actors,
            now: sceneCast.sceneSeconds,
            isInterior: game.streamer.interiorScene != nil,
            playerInConversation: game.dialogue.conversationSpeaker != nil,
            player: game.gameSession?.walkController.feetPosition
        )
        if let player = detection.playerDetection(of: actors.map(\.key)) {
            frame.detectsPlayer = player.detects
            frame.seesPlayer = player.sees
        }
        frame.speakers = detection.speakers(of: actors.map(\.key))
        frame.lookSlots = detection.lookSlots(of: actors.map(\.key))
        frame.talksWithPlayer = game.dialogue.dialogueMode.talkingActors
        let loaded = Set(actors.map(\.key))
        for partner in partners where !loaded.contains(partner) {
            frame.absentPartners[partner] = game.aiWorld.packageActorPosition(partner)
        }
        return frame
    }

    /// How far a small sandbox place still reaches, by its centre
    /// (docs/skyrim/dialogue/random-conversations.md).
    static func minimumTalkReach(of center: PackagePlaceReference.Kind?) -> Float {
        switch center {
        case .furniture: SocialTalkPlace.furnitureReach
        case .marker: SocialTalkPlace.markerReach
        case .actor, .other, nil: SocialTalkPlace.minimumReach
        }
    }

    /// xEdit's furniture animation enum: 1 sit, 2 lay. A lean counts as standing.
    static let sitAnimation: UInt16 = 1
    static let layAnimation: UInt16 = 2

    static func posture(of occupancy: FurnitureOccupancy?) -> SocialPosture {
        let type = occupancy?.seat.seat.animationType
        if type == Self.sitAnimation {
            return .sitting
        }
        return type == Self.layAnimation ? .sleeping : .standing
    }

    public func socialDetects(_ observer: SocialActor, _ other: SocialActor) -> Bool {
        detection.detects(other.key, by: observer.key) ?? socialCanSee(observer, other)
    }

    public func socialNotices(_ observer: SocialActor, _ other: SocialActor) -> Bool {
        detection.notices(other.key, by: observer.key) ?? socialCanSee(observer, other)
    }

    /// Eye to the body's chest, about half a standing actor's eye height.
    public func socialCanSee(_ observer: SocialActor, _ body: SocialActor) -> Bool {
        let eye = observer.feet + SIMD3(0, 0, PlayerCapsule.standard.eyeHeight)
        let chest = body.feet + SIMD3(0, 0, PlayerCapsule.standard.torsoHeight)
        return game.aiWorld.perceptionHasLineOfSight(from: eye, to: chest)
    }
}
