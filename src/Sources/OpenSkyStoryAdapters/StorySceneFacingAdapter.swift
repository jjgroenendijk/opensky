// Turns the body of a scene line's speaker to its listener while the line plays, and holds the
// line of a speaker that still talks with the player
// (docs/skyrim/dialogue/scenes.md#facing-the-listener).

import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyConditions
import OpenSkyDialogue
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyQuestsInterface
import OpenSkyRuntimeState
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

/// What `StorySceneFacingAdapter` reads from the session.
@MainActor
public protocol StorySceneFacingHost: AnyObject, SendableMetatype {
    var actorWorld: any ActorWorldPort { get }
    var dialogueMenu: any DialogueMenuPort { get }
    var dialogueWorld: any DialogueWorldPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var headTracking: any HeadTrackingPort { get }
    var idles: any IdlePort { get }
    var storyManager: any StoryManagerPort { get }
    var streamer: any CellStreamerPort { get }
    /// The pose the actor's clip holds now, keyed by bone name. Nil without a loaded rig.
    func animatedPose(for key: ReferenceKey) -> [String: float4x4]?
}

/// Part of `StoryWorldAdapter`, over its own narrow host.
struct StorySceneFacingAdapter {
    let game: any StorySceneFacingHost
    let state: StoryPartState
}

extension StorySceneFacingAdapter {
    /// `fAIMinAngleRangeToStartSceneDialogue`. The larger limit of a moving speaker has no
    /// use here, because the body of a walker does not turn, so its line never waits.
    static let startDegrees: Float = 20
    /// The body stops this close to the listener.
    static let facedDegrees: Float = 5
    static let fullTurnDegrees: Float = 360

    /// False while the line waits: the speaker still talks with the player, its head is off by
    /// more than 20 degrees, and the player is out of the head's reach.
    func sceneSpeakerFacesPlayer(_ speaker: ReferenceKey) -> Bool {
        guard
            game.headTracking.talksWithPlayer(speaker), mayTurn(speaker, to: .player),
            let aim = aim(of: speaker, at: .player),
            abs(aim.head) > MatrixMath.radians(fromDegrees: Self.startDegrees),
            game.headTracking.isLookOutOfRange(
                angle: aim.reach, before: state.waitedSpeakers.contains(speaker), for: speaker
            ),
            turn(speaker, to: aim.heading) != nil
        else { return true }
        state.waitingSpeakers.insert(speaker)
        return false
    }

    /// Runs the scenes for one frame, then turns each speaker of a line and lets go of those
    /// that are done.
    func runTurning(_ scenes: () -> [SceneCommand]) -> [SceneCommand] {
        state.waitedSpeakers = state.waitingSpeakers
        state.waitingSpeakers = []
        let commands = scenes()
        for speaker in state.waitedSpeakers.subtracting(state.waitingSpeakers).sorted() {
            release(speaker)
        }
        for case let .speak(line) in commands {
            follow(line)
        }
        for (speaker, facing) in state.lineFacings.sorted(by: { $0.key < $1.key }) {
            state.lineFacings[speaker] = stepped(facing, of: speaker)
        }
        return commands
    }

    private func follow(_ line: SceneLine) {
        if state.lineFacings.removeValue(forKey: line.speaker)?.isTurning == true {
            release(line.speaker)
        }
        guard line.facesTarget, let listener = line.lookAt, listener != line.speaker else { return }
        state.lineFacings[line.speaker] = SceneLineFacing(
            listener: listener, until: state.sceneSeconds + Double(line.seconds)
        )
    }

    /// One frame of the body's turn, or nil once the line has ended.
    private func stepped(_ facing: SceneLineFacing, of speaker: ReferenceKey) -> SceneLineFacing? {
        var next = facing
        guard
            state.sceneSeconds < facing.until, mayTurn(speaker, to: facing.listener),
            let aim = aim(of: speaker, at: facing.listener)
        else {
            if facing.isTurning {
                release(speaker)
            }
            next.isTurning = false
            return state.sceneSeconds < facing.until ? next : nil
        }
        next.isOutOfRange = game.headTracking.isLookOutOfRange(
            angle: aim.reach, before: facing.isOutOfRange, for: speaker
        )
        guard facing.isTurning || next.isOutOfRange else { return next }
        let left = turn(speaker, to: aim.heading).map(abs) ?? 0
        next.isTurning = left > MatrixMath.radians(fromDegrees: Self.facedDegrees)
        return next
    }

    /// Lets the body go, unless a fight or the player's dialogue holds it by now.
    private func release(_ speaker: ReferenceKey) {
        guard !isHeldElsewhere(speaker) else { return }
        _ = game.streamer.releaseActorFacing(speaker)
    }

    private func isHeldElsewhere(_ speaker: ReferenceKey) -> Bool {
        game.actorWorld.isInCombat(speaker) || isInPlayerDialogue(speaker)
    }

    private func isInPlayerDialogue(_ speaker: ReferenceKey) -> Bool {
        game.dialogueMenu.isOpen && game.dialogueMenu.speakerOrTarget == speaker
    }

    /// Whether the body of `speaker` may follow its look target.
    private func mayTurn(_ speaker: ReferenceKey, to listener: ReferenceKey) -> Bool {
        let flags = game.effectsWorld.race(of: speaker)?.flags ?? []
        return speaker != .player && !flags.contains(.neverTurnsToLook)
            && !usesFurniture(speaker) && !game.streamer.isActorWalking(speaker)
            && !game.actorWorld.isInCombat(speaker)
            && (listener == .player || !isInPlayerDialogue(speaker))
    }

    private func usesFurniture(_ actor: ReferenceKey) -> Bool {
        switch game.idles.furnitureResolution.uses[actor]?.sitState {
        case .loading, .readyToSit, .sitting, .readyToStand: true
        case .notSitting, nil: false
        }
    }

    /// The turn still left, or nil when there is no body to turn.
    private func turn(_ speaker: ReferenceKey, to heading: Float) -> Float? {
        game.streamer.turnActor(
            speaker, toHeading: heading,
            within: MatrixMath.radians(fromDegrees: Self.facedDegrees)
        )
    }

    private struct SpeakerAim {
        /// The flat turn left for the head, with its tracking on top of the clip.
        let head: Float
        /// The angle from the front of the head as the clip poses it, height included.
        let reach: Float
        let heading: Float
    }

    /// Nil when either has no loaded body, the speaker has no posed head, or the target is
    /// past the distance a head tracks.
    private func aim(of speaker: ReferenceKey, at listener: ReferenceKey) -> SpeakerAim? {
        guard
            let from = game.dialogueWorld.headPosition(of: speaker),
            let to = game.dialogueWorld.headPosition(of: listener),
            simd_distance(from, to) <= trackReach(of: speaker),
            let posed = game.animatedPose(for: speaker)?[HeadTrackingCore.headBone]?.columns.1,
            let facing = facing(of: speaker)
        else { return nil }
        let circle = MatrixMath.radians(fromDegrees: Self.fullTurnDegrees)
        let line = to - from
        let heading = atan2(line.x, line.y)
        let body = (heading - facing).remainder(dividingBy: circle)
        let front = simd_normalize(SIMD3(posed.x, posed.y, posed.z))
        // Two heads in one place have no line, so it counts as a flat one.
        let flat = max(simd_length(SIMD2(line.x, line.y)), .ulpOfOne)
        let local = simd_normalize(SIMD3(sin(body) * flat, cos(body) * flat, line.z))
        let headFacing = atan2(front.x, front.y) - game.headTracking.headTurn(of: speaker)
        return SpeakerAim(
            head: (body - headFacing).remainder(dividingBy: circle),
            reach: acos(min(max(simd_dot(front, local), -1), 1)),
            heading: heading
        )
    }

    private func trackReach(of speaker: ReferenceKey) -> Float {
        let size = game.effectsWorld.race(of: speaker)?.details.properties?.size
        return game.storyManager.social.headTrackReach(
            isLargeCreature: size == SocialLimits.largeCreatureRaceSize
        )
    }

    private func facing(of actor: ReferenceKey) -> Float? {
        game.streamer.npcTransform(for: actor)?.placement.rotation.z
            ?? game.streamer.referenceEntry(key: actor)?.placedActor?.placement.rotation.z
    }
}
