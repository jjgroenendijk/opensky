// The dialogue camera and its controls. A conversation turns the first-person view to the
// speaker's aim point, and the race menu glides to its own framing of the player. The speaker
// focus that holds the speaker still is a `DialogueCoordinator` call.
// See docs/skyrim/camera/dialogue.md and docs/skyrim/ui/race-menu.md#the-camera.

import Foundation
import OpenSkyCamera
import OpenSkyDialogue
import OpenSkyFormatsESM
import OpenSkyMenus
import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `DialogueCameraController` reads from the session. `GameViewController` conforms.
@MainActor
protocol DialogueCameraHost: AnyObject, SendableMetatype {
    var dialogue: any DialoguePort { get }
    var dialogueMenu: any DialogueMenuPort { get }
    var dialogueWorld: any DialogueWorldPort { get }
    var raceMenu: any RaceMenuPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var menuMode: any MenuModePort { get }
    var streamer: any CellStreamerPort { get }
}

/// Holds the readout's force toggle and target for `game`.
final class DialogueCameraController {
    unowned let game: any DialogueCameraHost
    /// Frames the selected actor with no conversation open.
    private(set) var isForced = false
    private(set) var target: DialogueCameraTarget = .crosshair
    /// The speaker the current turn was set up for; another speaker starts a new turn.
    private var aimedSpeaker: ReferenceKey?
    /// The race menu shot while it opens, shows, or glides back after closing.
    private var raceShot: RaceMenuShot?

    init(game: any DialogueCameraHost) {
        self.game = game
    }

    /// Points the camera at whoever is being talked to, and lets go when
    /// nobody is.
    func refreshFocus() {
        guard let gameSession = game.gameSession else { return }
        if refreshRaceMenuCamera(gameSession) {
            return
        }
        gameSession.setDialogueCameraFocus(nil)
        guard
            let speaker = speaker(),
            let aim = game.dialogueWorld.dialogueAimPoint(of: speaker)
        else {
            aimedSpeaker = nil
            gameSession.setDialogueSpeakerAim(nil)
            gameSession.setDialoguePointer(nil, viewSize: .zero)
            game.dialogueWorld.run(game.dialogue.releaseSpeakerFocus())
            return
        }
        if aimedSpeaker != speaker {
            gameSession.setDialogueSpeakerAim(nil)
            aimedSpeaker = speaker
        }
        gameSession.setDialogueSpeakerAim(aim)
        let pointer = game.menuMode.topMenu == .dialogueMenu ? game.menuMode.lastPointer : nil
        gameSession.setDialoguePointer(pointer?.location, viewSize: pointer?.viewSize ?? .zero)
        game.dialogueWorld.run(game.dialogue.focus(
            on: speaker,
            playerEye: gameSession.playerEyePosition
        ))
    }

    /// Opening stores the player's view and glides to the face framing, or the body
    /// framing for the limited menu; `ZoomPC` glides between them; closing glides back to
    /// the player's view before the camera lets go. False when no shot runs.
    private func refreshRaceMenuCamera(_ gameSession: any GameSessionPort) -> Bool {
        let now = Date().timeIntervalSinceReferenceDate
        let player = Self.playerPose(of: gameSession)
        let target: RaceMenuCamera.Pose
        if game.raceMenu.isOpen {
            let framing: RaceMenuCamera.Framing = game.raceMenu.isZoomedIn ? .face : .body
            if var shot = raceShot, !shot.isClosing {
                if shot.framing != framing {
                    shot.framing = framing
                    shot.glide = RaceMenuCameraGlide(from: shot.lastPose, startTime: now)
                }
                raceShot = shot
            } else {
                let start = raceShot?.lastPose ?? player
                raceShot = RaceMenuShot(
                    framing: framing, glide: RaceMenuCameraGlide(from: start, startTime: now),
                    facingYaw: raceShot?.facingYaw ?? player.yaw, lastPose: start
                )
            }
            target = RaceMenuCamera.pose(
                framing, subject: subject(of: gameSession, facingYaw: raceShot?.facingYaw ?? 0)
            )
        } else {
            guard var shot = raceShot else { return false }
            if !shot.isClosing {
                shot.isClosing = true
                shot.glide = RaceMenuCameraGlide(from: shot.lastPose, startTime: now)
            }
            guard !shot.glide.isDone(at: now) else {
                raceShot = nil
                return false
            }
            raceShot = shot
            target = player
        }
        guard var shot = raceShot else { return false }
        shot.lastPose = shot.glide.pose(to: target, at: now)
        raceShot = shot
        gameSession
            .setDialogueCameraFocus(DialogueCameraFocus(playerFrom: shot.lastPose.cinematicPose))
        return true
    }

    private func subject(
        of gameSession: any GameSessionPort, facingYaw: Float
    ) -> RaceMenuCamera.Subject {
        RaceMenuCamera.Subject(
            base: RaceMenuCamera.base(
                feet: gameSession.walkController.feetPosition,
                bodyHeight: gameSession.walkController.capsule.height
            ),
            facingYaw: facingYaw,
            aspectRatio: gameSession.renderer.drawableAspectRatio,
            fieldOfViewY: gameSession.viewFOVYRadians
        )
    }

    /// The player's own view, not the framed pose that stands in for it.
    static func playerPose(of gameSession: any GameSessionPort) -> RaceMenuCamera.Pose {
        let view = gameSession.dialogueRestorePose ?? gameSession.freeFlyCamera
        return RaceMenuCamera.Pose(eye: view.position, yaw: view.yaw, pitch: view.pitch)
    }

    /// The conversation outranks the force toggle, so forcing the camera and
    /// then talking to somebody else frames the one who speaks.
    func speaker() -> ReferenceKey? {
        if game.dialogueMenu.isOpen, let speaker = game.dialogueMenu.model.speakerKey {
            return speaker
        }
        guard isForced else { return nil }
        switch target {
        case .crosshair:
            return game.streamer.talk.speaker
        case .nearestActor:
            let streamer = game.streamer
            guard
                let gameSession = game.gameSession else { return nil }
            return streamer.nearestActorEntry(to: gameSession.playerEyePosition)?.key
        }
    }

    // MARK: - Snapshot
}

/// The race menu camera between frames.
private struct RaceMenuShot {
    var framing: RaceMenuCamera.Framing
    var glide: RaceMenuCameraGlide
    /// The player's facing when the menu opened. Read once, because the framed pose
    /// turns the view and would move the shot every frame.
    let facingYaw: Float
    var lastPose: RaceMenuCamera.Pose
    var isClosing = false
}
