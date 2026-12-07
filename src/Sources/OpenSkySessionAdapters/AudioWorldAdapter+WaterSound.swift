// What the water sound reads around the listener: the open sound of the water under it
// and which ground near it lies under water. See docs/formats/water.md#water-sound.

import OpenSkyAudio
import OpenSkyCells
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkyPhysics
import OpenSkyRenderCore
import OpenSkySessionInterface
import OpenSkyWorld

extension AudioWorldAdapter {
    /// The `WATR` `FNAM` bit that adds copy A of the open sound.
    static let waterFirstCopyFlag: UInt8 = 0x04

    func registerWaterSound(stage: SessionStage) {
        let streamer = stage.streamer
        stage.gameSession.audio.waterSoundInputs = { [weak self, weak streamer] listener in
            guard let self, let streamer else { return nil }
            return waterSoundFrame(listener: listener, streamer: streamer)
        }
    }

    func waterSoundFrame(listener: SIMD3<Float>, streamer: CellStreamer) -> WaterSoundFrame {
        let collision = streamer.collision
        let reading = collision.water(at: SIMD3(
            listener.x, listener.y, CellSceneComposition.anyHeight
        ))
        return WaterSoundFrame(
            listener: listener, isExterior: !streamer.isInterior,
            water: reading?.waterType.flatMap(openSound(ofWater:)),
            wetGround: { point in
                guard
                    let surface = collision.sampleWaterHeight(at: point),
                    let ground = collision.sampleTerrain(at: point)?.height,
                    ground <= surface
                else { return nil }
                return ground
            }
        )
    }

    /// The open sound of a water type in the load-order FormID space, and whether it plays copy A.
    func openSound(ofWater waterType: FormID) -> (sound: FormID, hasFirstCopy: Bool)? {
        let records = game.effects.records
        guard
            let water = records.waters.resolve(
                waterType, fromPlugin: FormIDResolver.loadOrderSpaceName
            ),
            let key = records.resolve(water.record.details.openSound, from: water),
            let sound = records.loadOrderFormID(key)
        else { return nil }
        return (sound, water.record.details.flags & Self.waterFirstCopyFlag != 0)
    }
}
