// What the water sound reads around the listener: the open sound of the water under it
// and which ground near it lies under water. See docs/skyrim/formats/water.md#water-sound.

import OpenSkyAudio
import OpenSkyFormatsESM
import OpenSkyGameData
import OpenSkySessionInterface
import OpenSkyWorld

/// What the water sound reads from the resident cells, each nil where nothing is loaded.
struct WaterSoundReads {
    var isExterior: () -> Bool?
    /// The water type of the water column at a point.
    var waterType: (SIMD2<Float>) -> FormID?
    var surface: (SIMD2<Float>) -> Float?
    var ground: (SIMD2<Float>) -> Float?
}

extension AudioWorldAdapter {
    /// The `WATR` `FNAM` bit that adds copy A of the open sound.
    static let waterFirstCopyFlag: UInt8 = 0x04

    /// Nil while no cells are loaded.
    func waterSoundFrame(listener: SIMD3<Float>, reads: WaterSoundReads) -> WaterSoundFrame? {
        guard let isExterior = reads.isExterior() else { return nil }
        return WaterSoundFrame(
            listener: listener, isExterior: isExterior,
            water: reads.waterType(SIMD2(listener.x, listener.y)).flatMap(openSound(ofWater:)),
            wetGround: { point in
                guard
                    let surface = reads.surface(point),
                    let ground = reads.ground(point),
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
