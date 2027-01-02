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
    /// The race menu's shot while the menu is open.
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

    /// Opening stores the player's view and glides to the face framing, or the body framing for
    /// the limited menu; `ZoomPC` glides between them. The menu closes when the glide back to
    /// the stored view ends. False when no shot runs.
    private func refreshRaceMenuCamera(_ gameSession: any GameSessionPort) -> Bool {
        let menu = game.raceMenu
        guard menu.isOpen else {
            raceShot = nil
            return false
        }
        let now = Date().timeIntervalSinceReferenceDate
        let player = Self.playerPose(of: gameSession)
        let framing: RaceMenuCamera.Framing = menu.isZoomedIn ? .face : .body
        var shot = raceShot ?? RaceMenuShot(
            from: player, framing: framing, modelReloads: menu.modelReloads, at: now
        )
        if menu.isClosing {
            guard shot.goBack(to: player, at: now) else {
                raceShot = nil
                menu.finishClosing()
                return false
            }
        } else {
            shot.show(
                framing, of: subject(of: gameSession, facingYaw: shot.facingYaw),
                modelReloads: menu.modelReloads, at: now
            )
        }
        raceShot = shot
        gameSession
            .setDialogueCameraFocus(DialogueCameraFocus(playerFrom: shot.lastPose.cinematicPose))
        return true
    }

    private func subject(
        of gameSession: any GameSessionPort, facingYaw: Float
    ) -> RaceMenuCamera.Subject {
        RaceMenuCamera.Subject(
            base: gameSession.movementMode == .walk ? RaceMenuCamera.base(
                feet: gameSession.walkController.feetPosition,
                bodyHeight: gameSession.walkController.capsule.height
            ) : gameSession.playerEyePosition,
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
