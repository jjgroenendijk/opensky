// App side of `FollowerCommandCoordinator`: the favour state, the use key and the pause
// key in command mode, and the follower's walk and act. The rules live in the
// coordinator (docs/skyrim/ai/follower-commands.md).

import OpenSkyActorsInterface
public import OpenSkyAIPackages
import OpenSkyCells
import OpenSkyCrimeInterface
import OpenSkyDialogueInterface
public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
import OpenSkyInventoryInterface
import OpenSkyMagicInterface
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyScriptingInterface
public import OpenSkySessionInterface
import OpenSkyWorld
public import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

/// What `FollowerCommandWorldAdapter` reads from the session. `GameSessionScope` conforms.
@MainActor
public protocol FollowerCommandWorldHost: AnyObject, SendableMetatype {
    var worldState: any WorldStateStorePort { get }
    var actorValues: any ActorValuePort { get }
    var actorWorld: any ActorWorldPort { get }
    var aiWorld: any AIWorldPort { get }
    var dialogue: any DialoguePort { get }
    var followerCommands: any FollowerCommandPort { get }
    var gameSession: (any GameSessionPort)? { get }
    var packages: any PackagePort { get }
    var scripts: any ScriptPort { get }
    var storyWorld: any StoryWorldPort { get }
    var streamer: any CellStreamerPort { get }
    var aiRecords: (any AIRecordsPort)? { get }
}

public final class FollowerCommandWorldAdapter {
    public let game: any FollowerCommandWorldHost
    private var pressedTarget: InteractionTarget?
    private var wasChoosing = false

    public let tasksHost: any FollowerCommandTasksHost

    public var tasks: FollowerCommandTasksAdapter {
        FollowerCommandTasksAdapter(
            game: tasksHost
        )
    }

    public init(game: some FollowerCommandWorldHost & FollowerCommandTasksHost) {
        tasksHost = game
        self.game = game
    }

    /// `SetDoingFavor` changed the flag: the follower says Show or Exit, and command
    /// mode starts or ends with it.
    public func favorStateChanged(_ actor: ReferenceKey, isDoingFavor: Bool) {
        sayFavorLine(isDoingFavor ? "SHOW" : "FEXT", follower: actor)
        if isDoingFavor {
            game.followerCommands.favorStarted(actor)
        } else {
            game.followerCommands.favorEnded(actor)
        }
    }

    /// Starts command mode as the follower's "do something" topic does.
    public func enterCommandMode(_ follower: ReferenceKey) {
        game.scripts.bridge?.updateScriptedState(of: follower) {
            $0.setFlag(ScriptedStateName.doingFavor, true)
        }
        favorStateChanged(follower, isDoingFavor: true)
    }

    /// Command mode picks a target farther away than the use key reaches. A Telekinesis
    /// effect makes the cast longer, and the use key still reaches no farther.
    public var pickReach: InteractionReach {
        let commands = game.followerCommands
        if commands.isChoosing {
            let distance = commands.settings.pickDistance
            return InteractionReach(cast: distance, limit: distance)
        }
        guard checks.playerHoldsTelekinesis() else { return .normal }
        return InteractionReach(
            cast: max(InteractionReach.normal.cast, tasksHost.magic.holdSettings.telekinesisReach),
            limit: InteractionReach.normal.limit
        )
    }

    /// The use key in command mode commands the target under the crosshair, or the
    /// ground there. True when the press was taken, so nothing in the world activates.
    public func takeActivation() -> Bool {
        guard game.followerCommands.isChoosing else { return takeFollowerPress() }
        let picked = game.streamer.interactionTarget
            .flatMap { game.streamer.referenceEntry(formID: $0.interaction.reference)?.key }
        let target = picked.flatMap(commandTarget) ?? (picked == nil ? checks.groundTarget() : nil)
        game.followerCommands.command(target)
        return true
    }

    /// A press on a living follower waits: a tap talks, a hold opens command mode.
    private func takeFollowerPress() -> Bool {
        guard
            let target = game.streamer.interactionTarget,
            let key = game.streamer.referenceEntry(formID: target.interaction.reference)?.key,
            game.streamer.referenceEntry(key: key)?.placedActor != nil,
            game.aiWorld.packageActorActivity(key) != .dead,
            game.scripts.bridge?.scriptedState(of: key)
                .flag(ScriptedStateName.playerTeammate) == true
        else { return false }
        pressedTarget = target
        game.followerCommands.useKeyDown(on: key)
        return true
    }

    /// Each frame while the use key waits on a follower: a release activates the
    /// follower as a normal press would, and a long enough hold opens command mode.
    public func advanceUseKey(by delta: Float, isDown: Bool) {
        switch game.followerCommands.advanceUseKey(by: delta, isDown: isDown) {
        case .tap:
            if let pressedTarget {
                game.streamer.residents.activate(pressedTarget)
            }
            pressedTarget = nil
        case let .hold(follower):
            pressedTarget = nil
            enterCommandMode(follower)
        case nil:
            break
        }
    }

    /// The crosshair while command mode runs, and once more as it ends to put the normal
    /// words back. Nil while command mode stays off.
    public func crosshair(
        for target: @autoclosure () -> InteractionTarget?,
        texts: GameSettingTexts<FollowerCommandText>
    ) -> (target: InteractionTarget?, prompt: String?)? {
        let commands = game.followerCommands
        let choosing = commands.isChoosing
        defer { wasChoosing = choosing }
        guard choosing || wasChoosing else { return nil }
        // The labelled target costs perk checks, so it is built only while choosing.
        let target = target()
        guard choosing, let follower = commands.phase.follower else { return (target, nil) }
        guard let target else {
            return (nil, checks.groundTarget() == nil ? nil : texts[.waitHere])
        }
        let key = game.streamer.referenceEntry(formID: target.interaction.reference)?.key
        guard
            let picked = key.flatMap(commandTarget),
            let verb = FollowerCommandPrompt.verb(for: picked, follower: follower)
        else { return (target, nil) }
        var interaction = target.interaction.relabelled(texts[verb])
        interaction.hidesPrompt = false
        interaction.fightsPlayer = false
        return (
            InteractionTarget(
                interaction: interaction,
                hitPosition: target.hitPosition, distance: target.distance
            ),
            nil
        )
    }

    /// The terrain test's step along the view ray, in units.
    static let terrainStep: Float = 32
}

extension FollowerCommandWorldAdapter: FollowerCommandWorld {
    public func followerCommandPosition(of actor: ReferenceKey) -> SIMD3<Float>? {
        game.aiWorld.packageActorPosition(actor)
    }

    public var followerCommandPlayerPosition: SIMD3<Float>? {
        game.gameSession?.walkController.feetPosition
    }

    public func sayFavorLine(_ subtype: FourCC, follower: ReferenceKey) {
        if let line = game.dialogue.favorLine(subtype, speaker: follower) {
            game.storyWorld.say(line, speaker: follower)
        }
    }

    public func endFavor(_ follower: ReferenceKey, announces: Bool) {
        game.scripts.bridge?.updateScriptedState(of: follower) {
            $0.setFlag(ScriptedStateName.doingFavor, nil)
        }
        if announces {
            sayFavorLine("FEXT", follower: follower)
        }
    }

    public func moveFollower(
        _ follower: ReferenceKey, to point: SIMD3<Float>
    ) -> PackageMoveResult {
        game.aiWorld.movePackageActor(PackageMove(follower, to: point))
    }

    public func stopFollower(_ follower: ReferenceKey) {
        game.aiWorld.stopPackageActor(follower)
    }

    public func holdFollower(_ follower: ReferenceKey) {
        game.packages.holdCommanded(follower)
    }

    public func releaseFollower(_ follower: ReferenceKey) {
        game.packages.releaseCommanded(follower)
    }

    public var followerCommandSettings: FollowerCommandSettings {
        game.aiRecords.map { .resolve(store: $0.gameSettings) } ?? .vanilla
    }
}

extension FollowerCommandWorldAdapter: FollowerCommandWorldPort {}
