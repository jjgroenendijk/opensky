// Tells head tracking whether a scene line turns its speaker's body, and holds the line of a
// speaker that still talks with the player
// (docs/skyrim/dialogue/scenes.md#facing-the-listener).

import Foundation
import OpenSkyActorPresentation
import OpenSkyDialogueInterface
import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import OpenSkyQuestsInterface
public import OpenSkySessionInterface
import OpenSkyWorldInterface
import OpenSkyWorldState
public import simd

/// What `StorySceneFacingAdapter` reads from the session.
@MainActor
public protocol StorySceneFacingHost: AnyObject, SendableMetatype {
    var dialogueWorld: any DialogueWorldPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var headTracking: any HeadTrackingPort { get }
    var storyManager: any StoryManagerPort { get }
    var streamer: any CellStreamerPort { get }
    /// The pose the actor's clip holds now, keyed by bone name. Nil without a loaded rig.
    func animatedPose(for key: ReferenceKey) -> [String: float4x4]?
}

/// Part of `StoryWorldAdapter`, over its own narrow host.
struct StorySceneFacingAdapter {
    let game: any StorySceneFacingHost
}

extension StorySceneFacingAdapter {
    /// `fAIMinAngleRangeToStartSceneDialogue`. The larger limit of a moving speaker has no
    /// use here, because the body of a walker does not turn, so its line never waits.
    static let startDegrees: Float = 20
    static let fullTurnDegrees: Float = 360

    /// False while the line waits: the speaker still talks with the player, its head is off by
    /// more than 20 degrees, and the player is out of the head's reach. Head tracking turns
    /// the body meanwhile.
    func sceneSpeakerFacesPlayer(_ speaker: ReferenceKey) -> Bool {
        let looks = game.headTracking
        return !(looks.talksWithPlayer(speaker) && looks.bodyMayTurn(speaker, to: .player)
            && looks.isLookOutOfRange(for: speaker)
            && headAngle(of: speaker, to: .player).map {
                abs($0) > MatrixMath.radians(fromDegrees: Self.startDegrees)
            } ?? false)
    }

    /// Runs the scenes for one frame. Each line says whether its speaker's body may turn.
    func runTurning(_ scenes: () -> [SceneCommand]) -> [SceneCommand] {
        let commands = scenes()
        for case let .speak(line) in commands {
            game.headTracking.setSceneFacing(line.facesTarget, for: line.speaker)
        }
        return commands
    }

    /// The flat turn left for the head as it is drawn. Nil when either has no loaded body, the
    /// speaker has no posed head, or the target is past the distance a head tracks.
    private func headAngle(of speaker: ReferenceKey, to listener: ReferenceKey) -> Float? {
        guard
            let from = game.dialogueWorld.headPosition(of: speaker),
            let to = game.dialogueWorld.headPosition(of: listener),
            simd_distance(from, to) <= trackReach(of: speaker),
            let front = game.animatedPose(for: speaker)?[HeadTrackingCore.headBone]?.columns.1,
            let facing = facing(of: speaker)
        else { return nil }
        let line = to - from
        return (atan2(line.x, line.y) - facing - atan2(front.x, front.y)).remainder(
            dividingBy: MatrixMath.radians(fromDegrees: Self.fullTurnDegrees)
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
