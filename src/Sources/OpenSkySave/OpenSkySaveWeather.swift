// WTHR chunk: the weather and its transition (docs/opensky/formats/save-world-chunks.md).

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkySaveInterface
import OpenSkyWorldState

nonisolated extension OpenSkySaveFormat.ChunkTag {
    static let weather = "WTHR"
}

nonisolated enum OpenSkySaveWeatherWriter {
    static func write(_ weather: SavedWeather<ReferenceKey>?, into writer: inout BinaryWriter) {
        guard let weather else { return }
        writer.writeChunk(tag: OpenSkySaveFormat.ChunkTag.weather) { payload in
            for key in [
                weather.weather, weather.previous, weather.chosen, weather.override,
                weather.region, weather.worldspace
            ] {
                payload.writeUInt8(key == nil ? 0 : 1)
                if let key {
                    payload.writeKey(key)
                }
            }
            payload.writeFloat32(weather.age)
            payload.writeFloat32(weather.progress)
            payload.writeUInt8(weather.isAccelerated ? 1 : 0)
        }
    }
}

nonisolated extension OpenSkySaveDecoder {
    static func decodeWeather(_ payload: Data) throws -> SavedWeather<ReferenceKey> {
        var reader = SaveReader(payload)
        var keys: [ReferenceKey?] = []
        for _ in 0 ..< 6 {
            let isPresent = try reader.uint8("WTHR form mark") != 0
            try keys.append(isPresent ? OpenSkySaveEntryDecoder.decodeKey(&reader) : nil)
        }
        let age = try reader.float32("WTHR age")
        let progress = try reader.float32("WTHR progress")
        guard age.isFinite, progress.isFinite else {
            throw OpenSkySaveError.invalidValue(context: "WTHR age \(age), progress \(progress)")
        }
        var weather = try SavedWeather<ReferenceKey>(
            weather: keys[0], age: age, progress: progress,
            isAccelerated: reader.uint8("WTHR faster mark") != 0
        )
        weather.previous = keys[1]
        weather.chosen = keys[2]
        weather.override = keys[3]
        weather.region = keys[4]
        weather.worldspace = keys[5]
        return weather
    }
}
