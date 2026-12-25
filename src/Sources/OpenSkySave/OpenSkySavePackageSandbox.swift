// One running sandbox in the `PKTR` chunk.
// Layout: docs/opensky/formats/save-actor-chunks.md.

import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyWorldState

nonisolated enum OpenSkySavePackageSandbox {
    /// The node, five counts, the list's seconds, and four flags.
    static let minimumSize = 32

    static func write(_ sandbox: SavedPackageSandbox, into payload: inout BinaryWriter) {
        payload.writeUInt32(UInt32(clamping: sandbox.node))
        payload.writeUInt8(sandbox.activity == nil ? 0 : 1)
        if let activity = sandbox.activity {
            write(activity, into: &payload)
        }
        payload.writeUInt32(UInt32(clamping: sandbox.list.count))
        for entry in sandbox.list {
            switch entry {
            case let .seat(seat):
                payload.writeUInt8(0)
                write(seat, into: &payload)
            case let .marker(marker):
                payload.writeUInt8(1)
                write(marker, into: &payload)
            }
        }
        payload.writeFloat32(sandbox.listSeconds)
        payload.writeUInt32(UInt32(clamping: sandbox.usedUp.count))
        for object in sandbox.usedUp {
            payload.writeKey(object)
        }
        payload.writeUInt32(UInt32(clamping: sandbox.weights.count))
        for (name, weight) in sandbox.weights.sorted(by: { $0.key < $1.key }) {
            payload.writeString(name)
            payload.writeUInt32(UInt32(clamping: weight))
        }
        write(sandbox.hours, into: &payload)
        write(sandbox.slotDay.map(Double.init), into: &payload)
        write(sandbox.servedSlot, into: &payload)
        for slots in [sandbox.meals, sandbox.nights] {
            payload.writeUInt32(UInt32(clamping: slots.count))
            for slot in slots {
                payload.writeUInt64(slot.start.bitPattern)
                payload.writeUInt64(slot.end.bitPattern)
            }
        }
    }

    /// An absent name is empty.
    private static func write(
        _ activity: SavedPackageSandbox.Activity, into payload: inout BinaryWriter
    ) {
        payload.writeString(activity.name ?? "")
        payload.writeFloat32(activity.length)
        payload.writeFloat32(activity.hoursLeft)
        payload.writeString(activity.seatUse ?? "")
        payload.writeUInt8(activity.seat == nil ? 0 : 1)
        if let seat = activity.seat {
            write(seat, into: &payload)
        }
        payload.writeUInt8(activity.marker == nil ? 0 : 1)
        if let marker = activity.marker {
            write(marker, into: &payload)
        }
    }

    private static func write(
        _ seat: SavedPackageSandbox.Seat, into payload: inout BinaryWriter
    ) {
        payload.writeKey(seat.furniture)
        payload.writeUInt32(UInt32(clamping: seat.index))
        payload.writeUInt32(UInt32(seat.animation))
        payload.writeUInt8(seat.isSpecial ? 1 : 0)
    }

    private static func write(
        _ marker: SavedPackageSandbox.Marker, into payload: inout BinaryWriter
    ) {
        payload.writeKey(marker.reference)
        payload.writeFloat32(marker.point.x)
        payload.writeFloat32(marker.point.y)
        payload.writeFloat32(marker.point.z)
    }

    private static func write(_ value: Double?, into payload: inout BinaryWriter) {
        payload.writeUInt8(value == nil ? 0 : 1)
        if let value {
            payload.writeUInt64(value.bitPattern)
        }
    }

    static func read(_ reader: inout SaveReader) throws -> SavedPackageSandbox {
        var sandbox = try SavedPackageSandbox(node: Int(reader.uint32("PKTR sandbox")))
        sandbox.activity = try reader.bool("PKTR activity flag") ? readActivity(&reader) : nil
        let entries = try count(&reader, "PKTR list count", size: 17)
        sandbox.list = try (0 ..< entries).map { _ in
            try reader.bool("PKTR entry kind")
                ? .marker(readMarker(&reader)) : .seat(readSeat(&reader))
        }
        sandbox.listSeconds = try reader.float32("PKTR list seconds")
        sandbox.usedUp = try (0 ..< count(&reader, "PKTR used count", size: 7)).map { _ in
            try OpenSkySaveEntryDecoder.decodeKey(&reader)
        }
        for _ in try 0 ..< count(&reader, "PKTR weight count", size: 6) {
            let name = try reader.string("PKTR weight name")
            sandbox.weights[name] = try Int(reader.uint32("PKTR weight"))
        }
        sandbox.hours = try readNumber(&reader)
        sandbox.slotDay = try readNumber(&reader).flatMap(Int.init(exactly:))
        sandbox.servedSlot = try readNumber(&reader)
        sandbox.meals = try readSlots(&reader)
        sandbox.nights = try readSlots(&reader)
        return sandbox
    }

    private static func readActivity(
        _ reader: inout SaveReader
    ) throws -> SavedPackageSandbox.Activity {
        let name = try reader.string("PKTR activity")
        var activity = SavedPackageSandbox.Activity(name: name.isEmpty ? nil : name)
        activity.length = try reader.float32("PKTR length")
        activity.hoursLeft = try reader.float32("PKTR hours left")
        let use = try reader.string("PKTR seat use")
        activity.seatUse = use.isEmpty ? nil : use
        activity.seat = try reader.bool("PKTR seat flag") ? readSeat(&reader) : nil
        activity.marker = try reader.bool("PKTR marker flag") ? readMarker(&reader) : nil
        return activity
    }

    private static func readSeat(_ reader: inout SaveReader) throws -> SavedPackageSandbox.Seat {
        try SavedPackageSandbox.Seat(
            furniture: OpenSkySaveEntryDecoder.decodeKey(&reader),
            index: Int(reader.uint32("PKTR seat")),
            animation: UInt16(truncatingIfNeeded: reader.uint32("PKTR seat animation")),
            isSpecial: reader.bool("PKTR special")
        )
    }

    private static func readMarker(
        _ reader: inout SaveReader
    ) throws -> SavedPackageSandbox.Marker {
        let reference = try OpenSkySaveEntryDecoder.decodeKey(&reader)
        let x = try reader.float32("PKTR marker x")
        let y = try reader.float32("PKTR marker y")
        let z = try reader.float32("PKTR marker z")
        return SavedPackageSandbox.Marker(reference: reference, point: SIMD3(x, y, z))
    }

    private static func readNumber(_ reader: inout SaveReader) throws -> Double? {
        try reader.bool("PKTR number flag")
            ? Double(bitPattern: reader.uint64("PKTR number")) : nil
    }

    private static func readSlots(
        _ reader: inout SaveReader
    ) throws -> [SavedPackageSandbox.Slot] {
        try (0 ..< count(&reader, "PKTR slot count", size: 16)).map { _ in
            try SavedPackageSandbox.Slot(
                start: Double(bitPattern: reader.uint64("PKTR slot start")),
                end: Double(bitPattern: reader.uint64("PKTR slot end"))
            )
        }
    }

    private static func count(
        _ reader: inout SaveReader, _ context: String, size: Int
    ) throws -> Int {
        try OpenSkySavePackageTree.readCount(&reader, context, size: size)
    }
}
