// The lights whose `SNAM` plays a sound: gathered per cell as it attaches, then each frame
// the ones neither disabled nor deleted play. See docs/formats/lighting.md.

import OpenSkyAudio
import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkySessionInterface
import OpenSkyWorld
import OpenSkyWorldInterface
import OpenSkyWorldState

/// One placed light that names a sound, as its cell attached.
struct PlacedLightSound {
    let entry: RuntimeReferenceEntry
    /// The descriptor, in the load-order FormID space.
    let sound: FormID
}

/// The lights with a sound, by the cell that holds them.
@MainActor
final class PlacedLightSounds {
    var byCell: [CellSceneLocation: [PlacedLightSound]] = [:]
}

extension AudioWorldAdapter {
    func registerPlacedLights(stage: SessionStage) {
        let streamer = stage.streamer
        streamer.events.onCellAttached.register(.audio) { [weak self] attachment in
            guard let self, let location = attachment.scene.location else { return }
            placedLights.byCell[location] = lightSounds(in: attachment.scene.references)
        }
        streamer.events.onCellDetached.register(.audio) { [weak self] location in
            self?.placedLights.byCell[location] = nil
        }
        stage.gameSession.audio.placedSoundSources = { [weak self, weak streamer] in
            guard let self, let streamer else { return [] }
            return placedSoundSources(streamer: streamer)
        }
    }

    /// The placed lights of one cell whose record names a sound.
    func lightSounds(in references: RuntimeReferenceIndex) -> [PlacedLightSound] {
        let records = game.effects.records
        return references.sortedEntries().compactMap { entry in
            guard
                let base = entry.placedReference?.base,
                let light = records.lights.resolve(
                    base, fromPlugin: FormIDResolver.loadOrderSpaceName
                ),
                let key = records.resolve(light.record.details.sound, from: light),
                let sound = records.loadOrderFormID(key)
            else { return nil }
            return PlacedLightSound(entry: entry, sound: sound)
        }
    }

    /// The light sounds that play this frame: those of lights neither disabled nor deleted.
    func placedSoundSources(streamer: CellStreamer) -> [PlacedSoundSource] {
        let world = game.worldState
        let enable = EnableParentResolver(
            delta: { world.delta(for: $0) },
            parent: { streamer.referenceEntry(formID: $0) }
        )
        return placedLights.byCell.values.joined().compactMap { light in
            let state = world.resolvedState(for: light.entry)
            guard !state.deletion.isDeleted else { return nil }
            let enabled = light.entry.enableParent == nil
                ? state.enableState.isEnabled : enable.isEnabled(light.entry)
            guard enabled else { return nil }
            return PlacedSoundSource(
                key: light.entry.key, sound: light.sound,
                position: state.transform.placement.position
            )
        }
    }
}
