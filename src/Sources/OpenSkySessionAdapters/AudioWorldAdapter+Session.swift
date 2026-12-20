// `AudioWorldAdapter` built over the started session: it registers its frame steps and
// session events as it is built (docs/opensky/decisions/session-scope.md).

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
        let sounds = StreamerSounds(game: game)
        streamer.events.onInteraction.register(.audio) { sounds.interaction($0) }
        streamer.events.onInteractionAnimation = { sounds.interactionAnimation($0) }
        streamer.events.onAmbienceContextChanged = { sounds.ambience($0) }
        streamer.events.isAcousticSpaceBase = { sounds.isAcousticSpace($0) }
        // The lights with a sound, gathered per cell (docs/skyrim/formats/lighting.md).
        streamer.events.onCellAttached.register(.audio) { [weak self] attachment in
            guard let self, let location = attachment.scene.location else { return }
            CellLights(owner: self).attach(location, references: attachment.scene.references)
        }
        streamer.events.onCellDetached.register(.audio) { [weak self] location in
            self?.placedLights.byCell[location] = nil
        }
        stage.gameSession.audio.placedSoundSources = { [weak self, weak streamer] in
            guard let self else { return [] }
            return LightSoundSources(owner: self)
                .sources { streamer?.referenceEntry(formID: $0) }
        }
        stage.gameSession.audio.projectileSoundSources = { [weak self] in
            self?.projectileSoundSources() ?? []
        }
        let water = StreamerSounds.waterReads(
            isExterior: { [weak streamer] in streamer.map { !$0.isInterior } },
            collision: { [weak streamer] in streamer?.collision }
        )
        stage.gameSession.audio.waterSoundInputs = { [weak self] listener in
            self?.waterSoundFrame(listener: listener, reads: water)
        }
        streamer.events.onMusicContextChanged = { sounds.music($0) }
        streamer.events.musicFeed.locationMusicType = {
            sounds.locationMusicType(of: $0.locationKey)
        }
    }

    /// The live projectiles whose `PROJ` has a sound in flight
    /// (docs/skyrim/formats/projectiles.md).
    func projectileSoundSources() -> [ProjectileSoundSource] {
        let records = game.effects.records
        let plugin = game.combat.explosions.itemPlugin
        return game.combat.liveProjectiles.compactMap { projectile in
            guard
                let key = records.resolve(
                    projectile.profile.visuals.flightSound,
                    fromPlugin: plugin
                ),
                let sound = records.loadOrderFormID(key)
            else { return nil }
            return ProjectileSoundSource(
                id: projectile.id, sound: sound, position: projectile.position,
                firedByPlayer: projectile.shooter == .player,
                isArrow: projectile.profile.kind == .arrow
            )
        }
    }

    /// The streamer's sound events, handed to the directors the game holds.
    struct StreamerSounds {
        weak var game: (any AudioWorldHost)?

        init(game: any AudioWorldHost) {
            self.game = game
        }

        func interaction(_ event: InteractionEvent) {
            game?.audio.soundDirector?.handleInteraction(event)
        }

        func interactionAnimation(_ event: InteractionAnimationEvent) {
            game?.audio.soundDirector?.handleInteractionAnimation(event)
        }

        func ambience(_ context: AmbienceContext) {
            game?.audio.soundDirector?.handleAmbienceContext(context)
        }

        func isAcousticSpace(_ base: UInt32) -> Bool {
            game?.audio.soundDirector?.isAcousticSpace(base) ?? false
        }

        func music(_ context: MusicContext) {
            game?.audio.musicDirector?.handleMusicContext(context)
        }

        func locationMusicType(of location: CellLocationKey) -> FormID? {
            game?.runtimeStateWorld.locationMusicType(of: location)
        }

        /// The water under the listener, read from the streamer's collision.
        static func waterReads(
            isExterior: @escaping () -> Bool?,
            collision: @escaping () -> CellStreamer.CollisionSteps?
        ) -> WaterSoundReads {
            WaterSoundReads(
                isExterior: isExterior,
                waterType: { point in
                    collision()?.water(
                        at: SIMD3(point.x, point.y, CellSceneComposition.anyHeight)
                    )?.waterType
                },
                surface: { collision()?.sampleWaterHeight(at: $0) },
                ground: { collision()?.sampleTerrain(at: $0)?.height }
            )
        }
    }
}
