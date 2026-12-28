// `MountWorldAdapter` built over the started session: it registers its frame steps and
// session events as it is built (docs/opensky/decisions/session-scope.md).

import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyCrimeInterface
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPlayer
import OpenSkyProgressionInterface
import OpenSkyRendering
import OpenSkyScriptingInterface
import OpenSkySessionInterface
public import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension MountWorldAdapter {
    /// Without a stage, as in a test, it registers nothing.
    public convenience init(
        game: some MountWorldHost & MountDragonRidingHost & MountCandidateHost & MountDismountHost,
        stage: SessionStage?
    ) {
        self.init(game: game)
        guard let stage else { return }
        registerMounts(stage: stage)
    }

    private func registerMounts(stage: SessionStage) {
        let gameSession = stage.gameSession
        gameSession.motion.playerMount = self
        gameSession.worldTick.register(.savedRide) { [weak self] _ in
            self?.advanceSavedRide()
        }
        dragonRidingHost.combat.riddenMountGate = { [weak self] key in
            self?.riddenMountGate(of: key)
        }
        doorGate.registerDoorGate()
    }
}

/// A mounted player opens no automatic door: the gate refuses it and says why. Any other
/// door lets a rider through (docs/skyrim/world/doors.md#automatic-doors).
final class MountDoorGate {
    let game: any MountWorldHost
    var mounts: any MountPort {
        game.mounts
    }

    init(game: any MountWorldHost) {
        self.game = game
    }

    func registerDoorGate() {
        let streamer = game.streamer
        streamer.activationGate.register(.mount) { [weak self] target in
            self?.refusal(of: target)
        }
        streamer.activationGate.refusals.register(.mount) { [weak self] event in
            guard let self, event.refusal == .mounted else { return }
            _ = game.messages.postNotification(mounts.settings.doorRefusal)
        }
    }

    func refusal(of target: InteractionTarget) -> ActivationRefusal? {
        mounts.isActive && target.interaction.isAutomaticDoor ? .mounted : nil
    }
}
