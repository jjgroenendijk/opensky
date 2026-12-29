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
    public let acts: StoryPlayerActsAdapter
    public let witnesses: StoryCommentWitnessAdapter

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
        sceneLines.advanceScripts()
        sceneLines.game.dialogueWorld.run(game.dialogue.advanceDialogueMode(now: now))
        // Before the acts of this frame, which make a short wait 0.1 s again.
        commentOnActs()
        acts.watchPlayer()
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
            attempt({ try runtime.pick(offer.info, speaker: speaker) }) != nil,
            let info = runtime.dialogue.info(offer.info)
        else { return nil }
        let seconds = sceneLines.lineDuration(of: info, speaker: speaker) ?? SceneLine
            .defaultSeconds
        sceneLines.speak(info: offer.info, speaker: speaker, lookAt: lookAt, seconds: seconds)
        return seconds
    }

    func sayAmbient(_ line: AmbientLine) {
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
            let groups = Dictionary(loop.perceptionGroups.flatMap { group in
                group.members.map { ($0, group.id) }
            }) { first, _ in first }
            let free = Dictionary(ambient.speakers.map { ($0.key, $0) }) { first, _ in first }
            var positions: [ReferenceKey: SIMD3<Float>] = [.player: player]
            for actor in actors {
                positions[actor.key] = actor.feet
            }
            let members = actors.compactMap { actor -> DetectionMember? in
                guard
                    !actor.isDead, let group = groups[actor.key],
                    let target = loop.combatTarget(of: actor.key) else { return nil }
                let speaker = free[actor.key]
                return DetectionMember(
                    key: actor.key, group: group, target: target, feet: actor.feet,
                    record: record(of: target, group: group),
                    canSpeak: speaker?.isFree == true && loop.actsInFight(actor.key)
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

        /// docs/skyrim/combat/detection-dialogue.md#a-groups-record-of-a-target
        private func record(of target: ReferenceKey, group: Int) -> DetectionRecord {
            let record = owner.game.perception.runtime?.combatRecord(of: target, group: group)
            return switch record?.phase {
            case .noticed where record?.isDetected(isCurrent: false) == true: .combat
            case .lost: .lost
            default: .alert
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
                let isFighting = loop?.phase(of: actor.key)?.isEngaged ?? false
                // An actor whose package ignores combat says no combat line.
                let isBystander = isFighting && loop?.actsInFight(actor.key) == false
                return AmbientSpeaker(
                    key: actor.key,
                    distanceToPlayer: simd_distance(actor.feet, player),
                    seesPlayer: state == .detected,
                    isFighting: isFighting,
                    isFree: !isBystander && !actor.isDead && !inScenes.contains(actor.key) && actor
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
