// RIDE chunk: who rides what, and the player's last ridden horse.
// Layout: docs/opensky/formats/save-actor-chunks.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyWorldInterface
import OpenSkyWorldState

nonisolated enum OpenSkySaveRides {
    private enum Flag {
        static let carrier: UInt8 = 1 << 0
        static let vehicle: UInt8 = 1 << 1
        static let lastMount: UInt8 = 1 << 2
        static let dragon: UInt8 = 1 << 3
        static let flies: UInt8 = 1 << 4
        static let flightMark: UInt8 = 1 << 5
        static let orbitMarker: UInt8 = 1 << 6
    }

    static func write(_ entries: [WorldStateSnapshotEntry], into writer: inout BinaryWriter) {
        OpenSkySaveStoryWriter.writeStory(
            (SavedRide.self, OpenSkySaveFormat.ChunkTag.rides), entries, &writer
        ) { ride, payload in
            payload.writeUInt8(flags(of: ride))
            if let carrier = ride.carrier {
                payload.writeKey(carrier)
            }
            if let lastMount = ride.lastMount {
                payload.writeKey(lastMount)
            }
            guard let dragon = ride.dragon else { return }
            payload.writeFloat32(dragon.landTimer)
            payload.writeUInt8(dragon.waitingOrder?.rawValue ?? 0)
            if let place = dragon.orbitMarker {
                payload.writeFloat32(place.x)
                payload.writeFloat32(place.y)
                payload.writeFloat32(place.z)
            }
        }
    }

    private static func flags(of ride: SavedRide) -> UInt8 {
        let set: [(Bool, UInt8)] = [
            (ride.carrier != nil, Flag.carrier),
            (ride.seat == .vehicle, Flag.vehicle),
            (ride.lastMount != nil, Flag.lastMount),
            (ride.dragon != nil, Flag.dragon),
            (ride.dragon?.flies == true, Flag.flies),
            (ride.dragon?.isFlightMarked == true, Flag.flightMark),
            (ride.dragon?.orbitMarker != nil, Flag.orbitMarker)
        ]
        return set.reduce(0) { $1.0 ? $0 | $1.1 : $0 }
    }

    static func decode(_ payload: Data) throws -> [SaveStoryEntry<SavedRide>] {
        try OpenSkySaveStoryDecoder.decode(
            payload, tag: OpenSkySaveFormat.ChunkTag.rides,
            minimumSize: OpenSkySaveFormat.minimumRideEntrySize
        ) { reader in
            let flags = try reader.uint8("RIDE flags")
            let has = { (flag: UInt8) in flags & flag != 0 }
            let carrier = try has(Flag.carrier)
                ? OpenSkySaveEntryDecoder.decodeKey(&reader) : nil
            let lastMount = try has(Flag.lastMount)
                ? OpenSkySaveEntryDecoder.decodeKey(&reader) : nil
            var ride = SavedRide(
                carrier: carrier, seat: has(Flag.vehicle) ? .vehicle : .saddle,
                lastMount: lastMount
            )
            guard has(Flag.dragon) else { return ride }
            let timer = try reader.float32("RIDE land timer")
            let order = try RiddenDragonOrder(rawValue: reader.uint8("RIDE waiting order"))
            let place = try has(Flag.orbitMarker) ? SIMD3(
                reader.float32("RIDE orbit marker"), reader.float32("RIDE orbit marker"),
                reader.float32("RIDE orbit marker")
            ) : nil
            ride.dragon = SavedRide.Dragon(
                flies: has(Flag.flies), waitingOrder: order, isFlightMarked: has(Flag.flightMark),
                landTimer: timer.isFinite ? max(0, timer) : 0, orbitMarker: place
            )
            return ride
        }
    }
}
