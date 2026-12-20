// The point of a package location "in cell": the first marker, door arrival, or static of
// the cell's references, else its last reference
// (docs/skyrim/ai/npc-door-travel.md#the-point-of-an-in-cell-location).

public import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyGameData
public import OpenSkyWorldInterface
import simd

nonisolated public enum InCellPoint {
    /// The candidate kinds, best first.
    public enum Kind: Int, Comparable, Sendable {
        case cocMarkerHeading, xMarkerHeading, xMarker, doorArrival, staticBase, other

        public static func < (lhs: Kind, rhs: Kind) -> Bool {
            lhs.rawValue < rhs.rawValue
        }
    }

    public struct Candidate: Equatable, Sendable {
        public var kind: Kind
        public var point: SIMD3<Float>

        public init(kind: Kind, point: SIMD3<Float>) {
            self.kind = kind
            self.point = point
        }
    }

    /// The `STAT` bases of the three markers in `Skyrim.esm`.
    static let markerKinds: [UInt32: Kind] = [
        0x32: .cocMarkerHeading, 0x34: .xMarkerHeading, 0x3B: .xMarker
    ]

    /// The first candidate of the best kind; with none better than `other`, the last one.
    public static func pick(_ candidates: [Candidate]) -> Candidate? {
        guard let best = candidates.map(\.kind).min() else { return nil }
        return best == .other
            ? candidates.last
            : candidates.first { $0.kind == best }
    }

    /// The record reads the choice needs, so a test can pass its own.
    public struct Records {
        /// Where a cell sits: its interior or its grid square.
        public var location: (FormID) -> CellSceneLocation?
        /// The CELL and the WRLD whose children hold a record.
        public var cell: (FormID) -> FormID?
        public var world: (FormID) -> FormID?
        /// The arrival a load door's partner stores.
        public var arrival: (PlacedReference) -> PlacedReference.Placement?
        public var baseType: (FormID) -> FourCC?

        public init(
            location: @escaping (FormID) -> CellSceneLocation?,
            cell: @escaping (FormID) -> FormID?, world: @escaping (FormID) -> FormID?,
            arrival: @escaping (PlacedReference) -> PlacedReference.Placement?,
            baseType: @escaping (FormID) -> FourCC?
        ) {
            self.location = location
            self.cell = cell
            self.world = world
            self.arrival = arrival
            self.baseType = baseType
        }

        public init(lookup: PlacedRecordLookup) {
            self.init(
                location: lookup.location(ofCell:), cell: lookup.cellFormID(holding:),
                world: lookup.worldFormID(holding:), arrival: lookup.arrival(through:),
                baseType: lookup.recordType(ofBase:)
            )
        }
    }

    /// What one reference of the cell offers. A load door offers its arrival point, which
    /// its partner door stores.
    public static func candidate(of reference: PlacedReference, records: Records) -> Candidate {
        if let kind = markerKinds[reference.base.rawValue] {
            return Candidate(kind: kind, point: reference.placement.position)
        }
        if reference.teleportDestination != nil, let arrival = records.arrival(reference) {
            return Candidate(kind: .doorArrival, point: arrival.position)
        }
        let kind: Kind = records.baseType(reference.base) == "STAT" ? .staticBase : .other
        return Candidate(kind: kind, point: reference.placement.position)
    }

    /// The candidates of `cell` among the persistent references, in their order. An exterior
    /// candidate counts only inside the cell's grid square.
    public static func point(
        of cell: FormID, placements: [PersistentPlacement], records: Records
    ) -> SIMD3<Float>? {
        guard let location = records.location(cell) else { return nil }
        let world = records.world(cell)
        let candidates = placements.compactMap { placement -> Candidate? in
            guard case let .reference(reference) = placement.record else { return nil }
            switch location {
            case .interior:
                guard records.cell(placement.formID) == cell else { return nil }
            case let .exterior(grid):
                guard
                    CellCoordinate(containing: reference.placement.position) == grid,
                    records.world(placement.formID) == world
                else { return nil }
            }
            return candidate(of: reference, records: records)
        }
        return pick(candidates)?.point
    }
}
