// `AudioWorldAdapter` built over the started session: it registers its frame steps and
// session events as it is built (docs/decisions/session-scope.md).

import OpenSkyActorPresentation
import OpenSkyAudio
import OpenSkyCells
import OpenSkyCombatInterface
import OpenSkyConditions
import OpenSkyEffects
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyLoading
import OpenSkyMenusInterface
import OpenSkyPhysics
import OpenSkyPlayer
import OpenSkyRenderCore
import OpenSkyRendering
import OpenSkyRuntimeState
import OpenSkySessionInterface
public import OpenSkyWorld
import OpenSkyWorldConditions
import OpenSkyWorldInterface
import OpenSkyWorldState
import simd

extension AudioWorldAdapter {
    /// Without a stage, as in a test, it registers nothing.
    public convenience init(
        game: some AudioWorldHosts,
        stage: SessionStage?
    ) {
        self.init(game: game)
        guard let stage else { return }
        registerAudioCallbacks(stage: stage)
    }

    private func registerAudioCallbacks(stage: SessionStage) {
        let streamer = stage.streamer
        streamer.events.onInteraction.register(.audio) { [weak game = self.game] event in
            game?.audio.soundDirector?.handleInteraction(event)
        }
        streamer.events.onInteractionAnimation = { [weak game = self.game] event in
            game?.audio.soundDirector?.handleInteractionAnimation(event)
        }
        streamer.events.onAmbienceContextChanged = { [weak game = self.game] context in
            game?.audio.soundDirector?.handleAmbienceContext(context)
        }
        streamer.events.isAcousticSpaceBase = { [weak game = self.game] base in
            game?.audio.soundDirector?.isAcousticSpace(base) ?? false
        }
        // The lights with a sound, gathered per cell (docs/formats/lighting.md).
        streamer.events.onCellAttached.register(.audio) { [weak self] attachment in
            guard let self, let location = attachment.scene.location else { return }
            placedLights.byCell[location] = lightSounds(in: attachment.scene.references)
        }
        streamer.events.onCellDetached.register(.audio) { [weak self] location in
            self?.placedLights.byCell[location] = nil
        }
        stage.gameSession.audio.placedSoundSources = { [weak self, weak streamer] in
            self?.placedSoundSources { streamer?.referenceEntry(formID: $0) } ?? []
        }
        let water = WaterSoundReads(
            isExterior: { [weak streamer] in streamer.map { !$0.isInterior } },
            waterType: { [weak streamer] point in
                streamer?.collision.water(
                    at: SIMD3(point.x, point.y, CellSceneComposition.anyHeight)
                )?.waterType
            },
            surface: { [weak streamer] in streamer?.collision.sampleWaterHeight(at: $0) },
            ground: { [weak streamer] in streamer?.collision.sampleTerrain(at: $0)?.height }
        )
        stage.gameSession.audio.waterSoundInputs = { [weak self] listener in
            self?.waterSoundFrame(listener: listener, reads: water)
        }
        streamer.events.onMusicContextChanged = { [weak game = self.game] context in
            game?.audio.musicDirector?.handleMusicContext(context)
        }
        streamer.events.musicFeed.locationMusicType = { [weak game = self.game] scene in
            game?.runtimeStateWorld.locationMusicType(of: scene.locationKey)
        }
    }
}
