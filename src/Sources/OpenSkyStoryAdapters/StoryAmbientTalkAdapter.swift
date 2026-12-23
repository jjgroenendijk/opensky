import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyDialogue
public import OpenSkyDialogueInterface
import OpenSkyFactionsInterface
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPerceptionInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import simd

/// What `StoryAmbientTalkAdapter` reads from the session.
@MainActor
public protocol StoryAmbientTalkHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var combat: any CombatPort { get }
    var dialogue: any DialoguePort { get }
    var factions: any FactionPort { get }
    var scripts: any ScriptPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var idleWorld: any IdleWorldPort { get }
    var packages: any PackagePort { get }
    var perception: any PerceptionPort { get }
    var streamer: any CellStreamerPort { get }
    var scenes: any ScenePort { get }
    var storyManager: any StoryManagerPort { get }
}

/// Part of `StoryWorldAdapter`, over its own narrow host.
public struct StoryAmbientTalkAdapter {
    public let game: any StoryAmbientTalkHost
    public let state: StoryPartState
    public let sceneCast: StorySceneCastAdapter
    public let sceneLines: StorySceneLinesAdapter

    /// How near the player a fighter must be for its detection line to be heard.
    static let detectionHearingDistance: Float = 4096
    /// `PKDT` interrupt flag 0x80: the package allows idle chatter.
    static let idleChatterFlag: UInt16 = 0x80
}

extension StoryAmbientTalkAdapter {
    /// Frames between ambient speech passes, so each pass reads the actors a few times
    /// a second rather than every frame.
    public static let ambientSpeechInterval = 15

    /// Runs the ambient pass on its interval.
    public func tickAmbientSpeech() {
        let now = sceneCast.sceneSeconds
        game.dialogue.advanceDialogueMode(now: now)
        if game.streamer.dynamicBodies.lastPushCount > 0 {
            commentOnPlayer(.knockOver)
        }
        state.framesSinceAmbientSpeech += 1
        guard state.framesSinceAmbientSpeech >= Self.ambientSpeechInterval else { return }
        state.framesSinceAmbientSpeech = 0
        let elapsed = Float(now - (state.lastAmbientSpeechSeconds ?? now))
        state.lastAmbientSpeechSeconds = now
        guard let frame = ambientSpeechFrame(now: now) else { return }
        for line in game.dialogue.ambientLines(frame, seconds: elapsed) {
            sayAmbient(line)
        }
        sayDetectionLines(frame)
    }

    /// The fighters grouped by target say their detection lines, such as when they lose
    /// the target or find it again.
    private func sayDetectionLines(_ ambient: AmbientSpeechFrame) {
        AmbientTalkReads(owner: self).sayDetectionLines(ambient)
    }

    /// Each actor that died since the last pass is seen by the living actors near it.
    /// A witness the rule turns on the killer starts combat with it and says its line.
    func witnessDeaths(
        among actors: [CombatActorObservation], killer: (ReferenceKey) -> ReferenceKey?
    ) {
        let dead = Set(actors.filter(\.isDead).map(\.key))
        defer { state.knownDead = dead }
        guard let known = state.knownDead, let loop = game.combat.loop else { return }
        for victim in actors where victim.isDead && !known.contains(victim.key) {
            guard let killer = killer(victim.key) else { continue }
            for actor in actors where !actor.isDead && actor.key != killer {
                guard
                    simd_distance(actor.feet, victim.feet) <= FriendDeathRule.witnessDistance,
                    FriendDeathRule.turnsOnKiller(witness(actor.key, of: victim.key, by: killer)),
                    loop.startCombat(actor.key, with: killer),
                    let info = game.dialogue.friendDeathLine(speaker: actor.key)
                else {
                    continue
                }
                sceneLines.speak(
                    info: info, speaker: actor.key, lookAt: nil, seconds: SceneLine.defaultSeconds
                )
            }
        }
    }

    private func witness(
        _ actor: ReferenceKey, of victim: ReferenceKey, by killer: ReferenceKey
    ) -> FriendDeathWitness {
        let factions = game.factions
        func isFriend(of other: ReferenceKey) -> Bool {
            factions.reaction(of: actor, toward: other).map { $0 <= .friend } ?? false
        }
        var witness = FriendDeathWitness()
        witness.isFriendOfVictim = isFriend(of: victim)
        witness.isFriendOfKiller = isFriend(of: killer)
        witness.isInCrimeFaction = factions.profile(of: actor)?.crimeFaction != nil
        if killer == .player {
            witness.isHostileToKiller = factions.hostility(of: actor) == .hostile
            witness.detectsKiller = game.perception.runtime?
                .state(observer: actor, target: .player).state == .detected
        } else {
            witness.isHostileToKiller = factions.reaction(of: actor, toward: killer) == .enemy
        }
        return witness
    }

    /// How far from the player an NPC still reacts with an idle.
    static let reactionDistance: Float = 400

    /// The player's actions that make an NPC pick a reaction idle, by their line subtype.
    static let reactionActions: [FourCC: ReactionPlayerAction] = [
        "SWMW": .swing, "PCPS": .projectileSpell, "FIWE": .bowShot
    ]

    /// Every calm NPC near the player that notices it picks a reaction idle.
    private func reactToPlayer(_ line: NPCSpeechLine) {
        guard
            case let .playerAction(subtype) = line, let action = Self.reactionActions[subtype],
            let frame = ambientSpeechFrame(now: sceneCast.sceneSeconds)
        else { return }
        let living = Set(game.actorWorld.combatActors().filter { !$0.isDead }.map(\.key))
        for witness in frame.speakers
            where living.contains(witness.key) && witness.seesPlayer && !witness.isFighting
            && witness.distanceToPlayer <= Self.reactionDistance
        {
            game.idleWorld.idles.react(to: ReactionMomentResolution(
                actor: witness.key, action: action
            ))
        }
    }

    /// The NPCs near the player react to `line`, such as a shout or a bow shot, and one
    /// witness comments on it.
    public func commentOnPlayer(_ line: NPCSpeechLine) {
        reactToPlayer(line)
        guard
            game.dialogue.isSharedReady(line, now: sceneCast.sceneSeconds),
            let frame = ambientSpeechFrame(now: sceneCast.sceneSeconds)
        else { return }
        if
            let said = game.dialogue.commentOnPlayer(
                line,
                witnesses: frame.speakers,
                now: frame.now
            )
        {
            sayAmbient(said)
        }
    }

    /// `speaker` says its line of `line`'s subtype now, if its wait allows.
    public func sayOwnLine(_ line: NPCSpeechLine, speaker: ReferenceKey) {
        guard let info = game.dialogue.npcLine(line, speaker: speaker, now: sceneCast.sceneSeconds)
        else {
            return
        }
        sayAmbient(AmbientLine(info: info, speaker: speaker, kind: line))
    }

    /// `speaker` says the first line of `subtype` its conditions allow, recorded as said.
    /// - Returns: the line's seconds, or nil when it had none to say.
    @discardableResult
    public func sayTopic(
        _ subtype: FourCC,
        speaker: ReferenceKey,
        lookAt: ReferenceKey?
    ) -> Float? {
        guard
            let runtime = game.dialogue.runtime,
            let offer = runtime.topics(subtype: subtype, speaker: speaker).offers.first,
            attempt({ try runtime.choose(offer.info, speaker: speaker) }) != nil,
            let info = runtime.dialogue.info(offer.info)
        else { return nil }
        let seconds = sceneLines.lineDuration(of: info, speaker: speaker) ?? SceneLine
            .defaultSeconds
        sceneLines.speak(info: offer.info, speaker: speaker, lookAt: lookAt, seconds: seconds)
        return seconds
    }

    private func sayAmbient(_ line: AmbientLine) {
        guard let info = game.dialogue.runtime?.dialogue.info(line.info) else { return }
        let seconds = sceneLines.lineDuration(of: info, speaker: line.speaker) ?? SceneLine
            .defaultSeconds
        let lookAt: ReferenceKey? = line.kind == .combatTaunt ? nil : .player
        sceneLines.speak(info: line.info, speaker: line.speaker, lookAt: lookAt, seconds: seconds)
    }

    private func ambientSpeechFrame(now: Double) -> AmbientSpeechFrame? {
        AmbientTalkReads(owner: self).ambientSpeechFrame(now: now)
    }

    // The author named these idles, so they play without their own conditions.
}

extension StoryAmbientTalkAdapter {
    /// Builds the detection lines and the ambient speech frame from the session's ports.
    struct AmbientTalkReads {
        let owner: StoryAmbientTalkAdapter

        func sayDetectionLines(_ ambient: AmbientSpeechFrame) {
            let game = owner.game
            let sceneLines = owner.sceneLines
            guard
                let loop = game.combat.loop,
                let player = game.gameSession?.walkController.feetPosition
            else { return }
            let actors = game.actorWorld.combatActors()
            owner.witnessDeaths(among: actors) { [scripts = game.scripts] victim in
                scripts.bridge?.scriptedState(of: victim).form(ScriptedStateName.killer)
            }
            let free = Dictionary(ambient.speakers.map { ($0.key, $0) }) { first, _ in first }
            var positions: [ReferenceKey: SIMD3<Float>] = [.player: player]
            for actor in actors {
                positions[actor.key] = actor.feet
            }
            let members = actors.compactMap { actor -> DetectionMember? in
                guard
                    !actor.isDead,
                    let target = loop.combatTarget(of: actor.key) else { return nil }
                let speaker = free[actor.key]
                return DetectionMember(
                    key: actor.key, target: target, feet: actor.feet,
                    isSearching: loop.activity(of: actor.key) == .searching,
                    canSpeak: speaker?.isFree == true
                        && (speaker?.distanceToPlayer ?? .infinity) <= StoryAmbientTalkAdapter
                        .detectionHearingDistance
                )
            }
            let frame = DetectionDialogueFrame(
                members: members, now: ambient.now, targetPositions: positions,
                deadTargets: Set(actors.filter(\.isDead).map(\.key)), playerFeet: player
            )
            for line in game.dialogue.detectionLines(frame) {
                guard let info = game.dialogue.runtime?.dialogue.info(line.info) else { continue }
                let seconds = sceneLines.lineDuration(of: info, speaker: line.request.speaker)
                    ?? SceneLine.defaultSeconds
                sceneLines.speak(
                    info: line.info, speaker: line.request.speaker, lookAt: nil, seconds: seconds
                )
            }
        }

        func ambientSpeechFrame(now: Double) -> AmbientSpeechFrame? {
            let game = owner.game
            guard let player = game.gameSession?.walkController.feetPosition else { return nil }
            let inScenes = game.scenes.actorsInScenes()
            let conversation = game.dialogue.conversationSpeaker
            let perception = game.perception.runtime
            let loop = game.combat.loop
            let speakers = game.actorWorld.combatActors().map { actor in
                let flags = game.packages.runtime?.currentPackage(for: actor.key)?
                    .package.general.interruptFlags ?? 0
                let state = perception?.state(observer: actor.key, target: .player).state
                return AmbientSpeaker(
                    key: actor.key,
                    distanceToPlayer: simd_distance(actor.feet, player),
                    seesPlayer: state == .detected,
                    isFighting: loop?.phase(of: actor.key)?.isEngaged ?? false,
                    isFree: !actor.isDead && !inScenes.contains(actor.key) && actor
                        .key != conversation
                        && !game.storyManager.social.isWatchingCombat(actor.key),
                    allowsHello: flags & 0x01 != 0,
                    allowsIdleChatter: flags & StoryAmbientTalkAdapter.idleChatterFlag != 0
                )
            }
            return AmbientSpeechFrame(
                speakers: speakers, now: now, playerInConversation: conversation != nil
            )
        }
    }
}
