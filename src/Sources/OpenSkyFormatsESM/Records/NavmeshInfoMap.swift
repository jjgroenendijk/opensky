// NAVI record, the navmesh info map: one per plugin, listing every NAVM, where it
// lives, and which navmeshes link to which. It resolves links across navmeshes
// without walking every cell first.
// Layout documented in docs/skyrim/formats/navmesh.md.

import Foundation
public import OpenSkyFormatsCore
import simd

/// One NVMI entry: the index's view of a single NAVM.
nonisolated public struct NavmeshInfo: Sendable {
    public struct Flags: OptionSet, Equatable, Sendable {
        public let rawValue: UInt32

        public init(rawValue: UInt32) {
            self.rawValue = rawValue
        }

        /// The navmesh is an island: reachable only through its edge links.
        public static let isIsland = Flags(rawValue: 1 << 5)
        /// The navmesh holds a road marker: a navmesh search stops here and joins the
        /// `NVPP` paths (docs/skyrim/formats/navmesh.md#how-the-game-uses-an-entry).
        public static let roadMarker = Flags(rawValue: 1 << 6)
    }

    public let navmesh: FormID
    public let flags: Flags
    /// Approximate centre, in game units. Coarse by design — the index exists
    /// to pick candidates, not to path through them.
    public let approximateLocation: SIMD3<Float>
    public let preferredPercent: Float
    /// Navmeshes sharing an edge with this one.
    public let edgeLinks: [FormID]
    /// The subset of `edgeLinks` the generator marked preferred.
    public let preferredEdgeLinks: [FormID]
    /// DOOR REFRs reachable from this navmesh.
    public let doors: [FormID]
    /// Whether the skipped island block was present.
    public let hasIslandData: Bool
    public let location: NavmeshLocation

    public init(field: ESMField) throws {
        guard field.type == "NVMI" else {
            throw ESMError.malformed("expected NVMI field, got \(field.type)")
        }
        var reader = BinaryReader(field.data)
        navmesh = try FormID(reader.readUInt32())
        flags = try Flags(rawValue: reader.readUInt32())
        approximateLocation = try NavmeshDecoding.readVector3(&reader)
        preferredPercent = try reader.readFloat32()
        edgeLinks = try Self.readFormIDs(&reader, of: "edge link")
        preferredEdgeLinks = try Self.readFormIDs(&reader, of: "preferred edge link")
        doors = try Self.readDoors(&reader)
        hasIslandData = try reader.readUInt8() != 0
        if hasIslandData {
            try Self.skipIslandData(&reader)
        }
        location = try NavmeshDecoding.readLocation(&reader)
    }

    private static func readFormIDs(
        _ reader: inout BinaryReader,
        of what: String
    ) throws -> [FormID] {
        let count = try NavmeshDecoding.readCount(&reader, elementSize: 4, of: what)
        var ids: [FormID] = []
        ids.reserveCapacity(count)
        for _ in 0 ..< count {
            try ids.append(FormID(reader.readUInt32()))
        }
        return ids
    }

    /// Door links: each is a type key, followed by the REFR when the key is not 0.
    private static func readDoors(_ reader: inout BinaryReader) throws -> [FormID] {
        let count = try NavmeshDecoding.readCount(&reader, elementSize: 4, of: "door link")
        var doors: [FormID] = []
        doors.reserveCapacity(count)
        for _ in 0 ..< count {
            // The CRC of "PathingDoor", or 0 when no FormID follows.
            guard try reader.readUInt32() != 0 else { continue }
            try doors.append(FormID(reader.readUInt32()))
        }
        return doors
    }

    /// Consumes the island summary mesh without keeping it. Reading it is the
    /// only way to reach the pathing cell that follows.
    private static func skipIslandData(_ reader: inout BinaryReader) throws {
        _ = try reader.read(count: 24) // bounds minimum and maximum
        let triangles = try NavmeshDecoding.readCount(
            &reader,
            elementSize: 6,
            of: "island triangle"
        )
        _ = try reader.read(count: triangles * 6)
        let vertices = try NavmeshDecoding.readCount(&reader, elementSize: 12, of: "island vertex")
        _ = try reader.read(count: vertices * 12)
    }
}

nonisolated public struct NavmeshInfoMap: Sendable {
    public let editorID: String?
    /// NVER; 0x0C in `Skyrim.esm`.
    public let version: UInt32
    public let infos: [NavmeshInfo]
    /// NVSI — navmeshes this plugin deletes from its masters.
    public let deletedNavmeshes: [FormID]
    /// NVPP: the precomputed paths between road markers, and each road marker's navmesh.
    public let preferredPathing: NavmeshPreferredPathing
    /// NVMI entries that failed to decode. A malformed entry is skipped rather
    /// than failing the whole map: one bad index entry must not cost the engine
    /// every other navmesh in the plugin.
    public let malformedInfoCount: Int
    public let skipped: FieldTally

    public init(record: ESMRecord) throws {
        guard record.type == "NAVI" else {
            throw ESMError.malformed("expected NAVI record, got \(record.type)")
        }
        var editorID: String?
        var version: UInt32 = 0
        var infos: [NavmeshInfo] = []
        var deleted: [FormID] = []
        var pathing = NavmeshPreferredPathing(paths: [], roadMarkers: [:])
        var malformed = 0
        var skipped = FieldTally()
        for field in try record.fields() {
            var reader = BinaryReader(field.data)
            switch field.type {
            case "EDID":
                editorID = try reader.readZString()
            case "NVER":
                version = try reader.readUInt32()
            case "NVMI":
                if let info = attempt({ try NavmeshInfo(field: field) }) {
                    infos.append(info)
                } else {
                    malformed += 1
                }
            case "NVPP":
                pathing = try NavmeshPreferredPathing(&reader)
            case "NVSI":
                deleted = try Self.readDeleted(&reader)
            default:
                skipped.note(.unknownField(field.type))
            }
        }
        self.skipped = skipped
        self.editorID = editorID
        self.version = version
        self.infos = infos
        deletedNavmeshes = deleted
        preferredPathing = pathing
        malformedInfoCount = malformed
    }

    public var precomputedPathCount: Int {
        preferredPathing.paths.count
    }

    public var roadMarkerCount: Int {
        preferredPathing.roadMarkers.count
    }

    /// NVSI is a bare FormID array with no leading count: it fills the field.
    private static func readDeleted(_ reader: inout BinaryReader) throws -> [FormID] {
        var ids: [FormID] = []
        ids.reserveCapacity(reader.bytesRemaining / 4)
        while reader.bytesRemaining >= 4 {
            try ids.append(FormID(reader.readUInt32()))
        }
        return ids
    }
}

/// `NAVI` `NVPP`: the navmeshes of each precomputed path, and the road marker number of
/// each road-marker navmesh (docs/skyrim/formats/navmesh.md#navi).
nonisolated public struct NavmeshPreferredPathing: Equatable, Sendable {
    public let paths: [[FormID]]
    public let roadMarkers: [FormID: UInt32]

    public init(paths: [[FormID]], roadMarkers: [FormID: UInt32]) {
        self.paths = paths
        self.roadMarkers = roadMarkers
    }

    init(_ reader: inout BinaryReader) throws {
        let count = try NavmeshDecoding.readCount(&reader, elementSize: 4, of: "preferred path")
        var paths: [[FormID]] = []
        paths.reserveCapacity(count)
        for _ in 0 ..< count {
            let ids = try NavmeshDecoding.readCount(&reader, elementSize: 4, of: "path navmesh")
            var path: [FormID] = []
            path.reserveCapacity(ids)
            for _ in 0 ..< ids {
                try path.append(FormID(reader.readUInt32()))
            }
            paths.append(path)
        }
        let markers = try NavmeshDecoding.readCount(&reader, elementSize: 8, of: "road marker")
        var roadMarkers: [FormID: UInt32] = [:]
        for _ in 0 ..< markers {
            let navmesh = try FormID(reader.readUInt32())
            roadMarkers[navmesh] = try reader.readUInt32()
        }
        self.paths = paths
        self.roadMarkers = roadMarkers
    }
}
