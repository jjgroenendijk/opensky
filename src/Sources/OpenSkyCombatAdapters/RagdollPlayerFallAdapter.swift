import OpenSkyAudio
import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMenusInterface
import OpenSkyRenderCore
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface

/// What `RagdollPlayerFallAdapter` reads from the session.
@MainActor
public protocol RagdollPlayerFallHost: AnyObject, SendableMetatype {
    var audio: any AudioPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var hud: any HUDPort { get }
    var mapWorld: any MapWorldPort { get }
    var messages: any MessageCoordinatorPort { get }
    func quitToMainMenu()
    var ragdoll: any RagdollPort { get }
    var saveGames: any SaveGameWorldPort { get }
    var scripts: any ScriptPort { get }
    var titleMenu: any TitleMenuPort { get }
}

/// Part of `RagdollWorldAdapter`, over its own narrow host.
struct RagdollPlayerFallAdapter {
    let game: any RagdollPlayerFallHost
    let recovery: RagdollRecoveryAdapter
    /// The side the bleedout camera starts from.
    let cameraSides: DownedCameraSides
}

extension RagdollPlayerFallAdapter {
    func advancePlayerDeath(delta: Float) {
        let isHeld = recovery.blocksBleedoutRecovery(of: .player)
        if game.ragdoll.playerDeath.isBleedingOut {
            game.ragdoll.recoverHealth(of: .player, delta: delta, isHeld: isHeld)
        }
        guard let health = recovery.bleedoutHealth(of: .player) else { return }
        let sample = PlayerHealthSample(
            points: health.current,
            atZero: recovery.zeroHealthOutcome(of: .player, killer: nil), isHeld: isHeld
        )
        for command in game.ragdoll.advancePlayerDeath(by: delta, health: sample) {
            run(command)
        }
    }

    private var deathTexts: GameSettingTexts<PlayerDeathText> {
        game.mapWorld.settingTexts(PlayerDeathText.self)
    }

    /// `IsBleedingOut` reads this for the player as for any actor.
    private func setPlayerBleedingOut(_ bleedsOut: Bool?) {
        game.scripts.bridge?.updateScriptedState(of: .player) {
            $0.setFlag(ScriptedStateName.bleedingOut, bleedsOut)
        }
    }

    private func run(_ command: PlayerDeathCommand) {
        switch command {
        case .enterBleedout:
            setPlayerBleedingOut(true)
            _ = game.scripts.bridge?.stopActorCombat(.player)
            game.gameSession?.locomotion.raise(RagdollGraphNames.bleedOutStart)
            showDownedPlayer(slowsTime: true)
            game.audio.soundDirector?.playAnimationSound(
                editorID: Self.slowTimeLoop, source: .player, node: nil, at: nil
            )
            game.hud.showNotification(deathTexts[.bleedingOut])
            game.scripts.runtime?.queueEnterBleedout(actor: .player)
        case .spareHealth:
            recovery.spareHealth(of: .player)
        case .leaveBleedout:
            setPlayerBleedingOut(nil)
            if !game.ragdoll.knockdowns.isKnockedDown(.player) {
                game.gameSession?.locomotion.raise(RagdollGraphNames.bleedOutStop)
            }
            game.gameSession?.setDownedView(.end)
            stopSlowTimeLoop()
        case .die:
            _ = game.scripts.bridge?.stopActorCombat(.player)
            showPlayerFall()
            showDownedPlayer(slowsTime: false)
            game.audio.musicDirector?.playSpecialMusic(.death)
            game.hud.showNotification(deathTexts[.reloading])
        case .reloadNewestSave:
            reloadNewestSave()
        }
    }

    private static let slowTimeLoop = "MAGShoutSlowTimeActiveLP"

    func stopSlowTimeLoop() {
        game.audio.soundDirector?.stopAnimationSound(
            editorID: Self.slowTimeLoop, source: .player
        )
    }

    private func showDownedPlayer(slowsTime: Bool) {
        let side = cameraSides.next()
        game.gameSession?.setDownedView(.begin(side: side, slowsTime: slowsTime))
    }

    /// The body falls as a ragdoll. A first-person eye sits inside the head, so the
    /// view steps out to third person to show it.
    private func showPlayerFall() {
        if game.gameSession?.movementMode.isPlayerControlled == true {
            game.gameSession?.setMovementMode(.thirdPerson)
        }
        game.ragdoll.dropPlayerBody()
    }

    /// With no save, the player picks between loading again and the main menu.
    private func reloadNewestSave() {
        let newest = game.saveGames.saveRows.filter { !$0.isImport }
            .max { $0.savedAt < $1.savedAt }
        if let newest {
            game.titleMenu.load(newest.slot)
            return
        }
        let texts = deathTexts
        game.messages.presentChoices(
            text: texts[.reloading],
            buttons: [texts[.loadOption], texts[.menuOption]]
        ) { index in
            if index == 0 {
                reloadNewestSave()
            } else {
                game.ragdoll.resetForLoad()
                game.quitToMainMenu()
            }
        }
    }
}
