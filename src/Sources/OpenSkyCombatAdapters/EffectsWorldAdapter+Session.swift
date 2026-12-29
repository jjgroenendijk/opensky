// `EffectsWorldAdapter` built over the started session: it registers its frame steps and
// session events as it is built (docs/opensky/decisions/session-scope.md).

public import Foundation
import OpenSkyActorPresentation
import OpenSkyActorsInterface
import OpenSkyCells
import OpenSkyCombat
import OpenSkyCombatInterface
import OpenSkyEffects
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyMagicInterface
import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRenderResources
import OpenSkyScriptingInterface
import OpenSkySessionInterface
public import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension EffectsWorldAdapter {
    /// Without a stage, as in a test, it registers nothing.
    public convenience init(
        game: some EffectsWorldHosts,
        stage: SessionStage?,
        now: @escaping () -> Date
    ) {
        self.init(game: game, now: now)
        guard let stage else { return }
        frames.registerEffects(stage: stage)
    }
}

extension EffectsFrameStep {
    func registerEffects(stage: SessionStage) {
        let provider = stage.data
        let streamer = stage.streamer
        let gameSession = stage.gameSession
        guard let records = provider.effectRecords else { return }
        gameSession.sky.imageSpaceLinks = ImageSpaceLinks(
            records: records, weatherPlugin: FormIDResolver.loadOrderSpaceName
        )
        let frameSteps = gameSession.frameSteps
        frameSteps.register(.effects) { [weak self, weak gameSession, weak streamer] position in
            guard let self, let gameSession else { return }
            state.cameraPosition = position
            let now = now()
            let renderer = gameSession.renderer
            // Only the full sky takes the weather's image space (docs/skyrim/sky/modes.md).
            let map = gameSession.showsWorldMapSky
            let sky = map ? nil : streamer?.skyScene
            gameSession.sky.skyMode = sky?.skyMode ?? .full
            gameSession.sky.imageSpaceLinks?.interior = sky.flatMap { scene in
                scene.skyMode == .full ? nil : InteriorImageSpace(
                    imageSpace: scene.imageSpace, plugin: FormIDResolver.loadOrderSpaceName
                )
            }
            let paused = gameSession.worldSimPaused
            let elapsed = lastFrame.map { Float(now.timeIntervalSince($0)) } ?? 0
            let seconds = paused ? 0 : min(elapsed, Self.longestStep)
            lastFrame = paused ? nil : now
            let races = EffectsRaceReads(game: hosts, worldState: hosts.worldState, state: state)
            frameLooks.attachRaceEffects { races.race(of: $0)?.formID }
            showWeatherEffects(gameSession.sky.weatherEffects)
            retargetModifiers(&gameSession.imageSpace.modifiers)
            stopEndedHitSounds(seconds)
            EffectsHazardLooksAdapter(game: hosts, state: state).step(seconds)
            hosts.combat.explosions.advance(seconds)
            EffectsDestructionAdapter(game: hosts).step(seconds, burns: &state.burns)
            let placement = EffectsEffectPlacementAdapter(game: hosts, state: state)
            placement.stepHealthCues(seconds, gameSession: gameSession)
            do {
                try hosts.effects.step(
                    seconds,
                    extraModels: frameLooks.extraModels() + placement.hungModels()
                        + heldLightModels(),
                    renderer: renderer
                )
            } catch {
                Self.logger.error(
                    "[ERROR] effect draw lists: \(String(describing: error), privacy: .public)"
                )
            }
            let uptime = now.timeIntervalSinceReferenceDate
            let delta = Float(uptime - (state.lastImpulseStep ?? uptime))
            state.lastImpulseStep = uptime
            if gameSession.movementMode.isPlayerControlled {
                hosts.combat.impulses?.advance(deltaTime: delta)
            }
        }
    }
}

extension EffectsFrameStep {
    /// Stops the On Hit sounds of Effects Persist effects that ended.
    func stopEndedHitSounds(_ seconds: Float) {
        let director = hosts.gameSession?.soundDirector
        let worldState = hosts.worldState
        let ended = state.lastingHitSounds.advance(seconds) { effect, target in
            worldState.component(ActiveEffectState.self, for: target)?
                .hasAwakeEffect(effect) == true
        }
        for ended in ended {
            director?.stopSound(formID: ended.sound, source: ended.target)
        }
    }
}

extension EffectsFrameStep {
    /// A modifier started for a reference follows its centre each frame, and one started
    /// for a model at a point, such as an explosion's, the centre of the model's bounds.
    func retargetModifiers(_ modifiers: inout ImageSpaceModifierRuntime) {
        guard
            modifiers.instances.contains(where: { $0.targetActor != nil || $0.targetModel != nil })
        else { return }
        let placement = EffectsEffectPlacementAdapter(game: hosts, state: state)
        let effects = hosts.effects
        modifiers.retarget {
            placement.effectCentre(of: $0)
        }
        modelCentre: {
            effects.modelCentre(of: $0)
        }
    }
}

extension EffectsFrameStep {
    private static let logger = EngineLogger(
        subsystem: "nl.jjgroenendijk.opensky",
        category: "Effects"
    )
}

extension EffectsFrameStep {
    /// The torches and other carried lights in the actors' hands.
    func heldLightModels() -> [VisualEffectModel] {
        EffectsHeldLightsAdapter(
            game: hosts, placement: EffectsEffectPlacementAdapter(game: hosts, state: state)
        )
        .heldLights().map(\.model)
    }
}

extension EffectsFrameStep {
    /// Starts the weather effects the sky wants and stops the rest.
    func showWeatherEffects(_ wanted: [FormID]) {
        let wantedSet = Set(wanted)
        for effect in state.weatherEffects.subtracting(wantedSet) {
            hosts.effects.showWeatherEffect(effect, shown: false)
        }
        for effect in wantedSet.subtracting(state.weatherEffects) {
            hosts.effects.showWeatherEffect(effect, shown: true)
        }
        state.weatherEffects = wantedSet
    }
}
