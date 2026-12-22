// Whether a scene line waits until its speaker's head has turned to the listener
// (docs/skyrim/dialogue/conversation-scenes.md).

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
    var dialogueWorld: any DialogueWorldPort { get }
    var effectsWorld: any EffectsWorldPort { get }
    var headTracking: any HeadTrackingPort { get }
    var idles: any IdlePort { get }
    var storyManager: any StoryManagerPort { get }
    var streamer: any CellStreamerPort { get }
    var vehicleWorld: any VehicleWorldPort { get }
    /// The pose the actor's clip holds now, keyed by bone name. Nil without a loaded rig.
    func animatedPose(for key: ReferenceKey) -> [String: float4x4]?
}

/// Part of `StoryWorldAdapter`, over its own narrow host.
struct StorySceneFacingAdapter {
    let game: any StorySceneFacingHost
    let state: StoryPartState
}

extension StorySceneFacingAdapter {
    /// The game's limit before a scene line, for the speaker's head: 20 degrees, and 80 while
    /// the speaker walks (docs/skyrim/dialogue/conversation-scenes.md).
    static let standingFaceDegrees: Float = 20
    static let walkingFaceDegrees: Float = 80
    /// A target further to the side than this cannot be tracked, so the line does not wait.
    static let trackedSideDegrees: Float = 120
    static let fullTurnDegrees: Float = 360

    func sceneSpeakerFaces(
        _ speaker: ReferenceKey, _ listener: ReferenceKey, isPartner: Bool
    ) -> Bool {
        let waits = waitsForHead(speaker, listener, isPartner: isPartner)
        if waits {
            state.turningSpeakers.insert(speaker)
        }
        return !waits
    }

    /// Runs the scenes for one frame, then lets go of each speaker whose line no longer
    /// waits for its turn, as when its scene was stopped.
    func runTurning(_ scenes: () -> [SceneCommand]) -> [SceneCommand] {
        let before = state.turningSpeakers
        state.turningSpeakers = []
        let commands = scenes()
        for speaker in before.subtracting(state.turningSpeakers).sorted() {
            _ = game.streamer.releaseActorFacing(speaker)
        }
        return commands
    }

    private func waitsForHead(
        _ speaker: ReferenceKey, _ listener: ReferenceKey, isPartner: Bool
    ) -> Bool {
        guard
            speaker != .player, !(isResting(speaker) && isResting(listener)),
            !shareMount(speaker, listener),
            let turns = turns(of: speaker, to: listener), turns.distance <= trackReach(of: speaker)
        else { return false }
        let isWalking = game.streamer.isActorWalking(speaker)
        let limit = isWalking ? Self.walkingFaceDegrees : Self.standingFaceDegrees
        guard abs(turns.head) > MatrixMath.radians(fromDegrees: limit) else { return false }
        let side = MatrixMath.radians(fromDegrees: Self.trackedSideDegrees)
        guard
            isPartner || abs(turns.body) <= side,
            game.headTracking.isLookOutOfRange(turn: turns.body, for: speaker)
        else { return false }
        return turnsBody(speaker, toHeading: turns.heading)
    }

    private struct SpeakerTurns {
        let head: Float
        let body: Float
        let heading: Float
        /// Between the two heads.
        let distance: Float
    }

    /// A head does not track a target farther away, so the line does not wait.
    private func trackReach(of speaker: ReferenceKey) -> Float {
        let size = game.effectsWorld.race(of: speaker)?.details.properties?.size
        return game.storyManager.social.headTrackReach(
            isLargeCreature: size == SocialLimits.largeCreatureRaceSize
        )
    }

    private func shareMount(_ first: ReferenceKey, _ second: ReferenceKey) -> Bool {
        let links = game.vehicleWorld.vehicles.core.links
        guard
            let mine = links[first], case .bone = mine.seat,
            let other = links[second], case .bone = other.seat
        else { return false }
        return mine.carrier == other.carrier
    }

    /// True for an NPC in a seat or a bed. A pair of them talks without a turn.
    private func isResting(_ actor: ReferenceKey) -> Bool {
        actor != .player && game.idles.furnitureResolution.uses[actor]?.sitState == .sitting
    }

    /// Asks the body to turn, which carries the head round. A seated body stays, and its line
    /// waits all the same. False only when there is no body to turn.
    private func turnsBody(_ speaker: ReferenceKey, toHeading heading: Float) -> Bool {
        guard !game.streamer.isActorWalking(speaker), !isResting(speaker) else { return true }
        return game.streamer.turnActor(
            speaker, toHeading: heading,
            within: MatrixMath.radians(fromDegrees: Self.standingFaceDegrees)
        ) != nil
    }

    /// The flat turns from the speaker's head and body to its listener, and the heading of the
    /// line between them. Nil when either has no loaded body, or the speaker no posed head.
    private func turns(
        of speaker: ReferenceKey, to listener: ReferenceKey
    ) -> SpeakerTurns? {
        guard
            let from = game.dialogueWorld.headPosition(of: speaker),
            let to = game.dialogueWorld.headPosition(of: listener),
            let front = game.animatedPose(for: speaker)?[HeadTrackingCore.headBone]?.columns.1,
            let facing = facing(of: speaker)
        else { return nil }
        let circle = MatrixMath.radians(fromDegrees: Self.fullTurnDegrees)
        let heading = atan2(to.x - from.x, to.y - from.y)
        let body = (heading - facing).remainder(dividingBy: circle)
        let headFacing = atan2(front.x, front.y) - game.headTracking.headTurn(of: speaker)
        return SpeakerTurns(
            head: (body - headFacing).remainder(dividingBy: circle), body: body, heading: heading,
            distance: simd_distance(from, to)
        )
    }

    private func facing(of actor: ReferenceKey) -> Float? {
        game.streamer.npcTransform(for: actor)?.placement.rotation.z
            ?? game.streamer.referenceEntry(key: actor)?.placedActor?.placement.rotation.z
    }
}
