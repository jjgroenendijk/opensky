// `AnimationEventWorldAdapter` built over the started session: it registers its frame steps and
// session events as it is built (docs/opensky/decisions/session-scope.md).

import Foundation
import OpenSkyActorPresentation
import OpenSkyCamera
import OpenSkyFormatsAnimation
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyObjectAnimation
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyScriptingInterface
import OpenSkySessionInterface
public import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension AnimationEventWorldAdapter {
    /// Without a stage, as in a test, it registers nothing.
    public convenience init(game: any AnimationEventWorldHost, stage: SessionStage?) {
        self.init(game: game)
        guard let stage else { return }
        PlayerAnimationEventStep(game: game).registerAnimationEvent(stage: stage)
        stage.gameSession.audio.animationSoundPosition = { [weak self] source, node in
            guard let self else { return nil }
            return node.map { animationEventPosition(of: source, node: $0) }
                ?? animationEventPosition(of: source)
        }
    }
}

/// The frame step that hands the player's graph events to audio and scripts.
@MainActor
struct PlayerAnimationEventStep {
    let game: any AnimationEventWorldHost

    func registerAnimationEvent(stage: SessionStage) {
        let gameSession = stage.gameSession
        let game = game
        gameSession.frameSteps.register(.animationEvents) { [weak gameSession, weak game] _ in
            guard let gameSession else { return }
            let idles = game?.idleWorld.idles
            let events = gameSession.audio.animationEvents
            let locomotion = gameSession.locomotion
            // Read before the victim's death can end the pair.
            let killer = idles?.pairedAnimation(of: .player)
                .map { $0.lead == .player ? $0.partner : $0.lead }
            // The response files load with the idles, after this step is registered.
            let changes = idles?.eventChanges(for: .player) ?? [:]
            locomotion.graphEvents.changes = changes
            let names = locomotion.graphEvents.drainRaw(locomotion.animationEventConsumer)
            if let game {
                Self(game: game).hear(changes.engineEvents(names), killer: killer)
            }
            idles?.hearObjectEvents(names, from: .player)
            // The AI-driven player gets up too, as from the chopping block.
            for name in names {
                game?.idleWorld.handleFurnitureEvent(name, from: .player)
            }
            guard gameSession.movementMode.isPlayerControlled else { return }
            for name in names {
                events?.handle(name, from: .player)
            }
        }
    }

    /// A kill move's victim half sends `2_KillActor`, which the graph raises as `KillActor`;
    /// it and `KillMoveEnd` end the held death
    /// (docs/skyrim/animation/paired-animations.md#the-player-as-the-victim).
    func hear(_ engineEvents: [String], killer: ReferenceKey?) {
        for name in engineEvents {
            game.vehicleWorld.handlePlayerGraphEvent(name)
            let end = game.idleWorld.idles.endKillMoveHold(of: .player, on: name)
            guard
                let kill = KillMoveHoldRules.request(after: end, event: name, unheldKiller: killer)
            else { continue }
            game.scripts.bridge?.killActor(.player, killer: kill.killer)
        }
    }
}
