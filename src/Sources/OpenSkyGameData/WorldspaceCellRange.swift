// The cells a quest alias search walks in a worldspace: from `floor(NAM0 / 4096)` up to, but
// not including, `floor(NAM9 / 4096)`, with the bounds joined over every plugin
// (docs/skyrim/formats/world-records.md#how-the-game-uses-the-worldspace-extras).

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
import simd

nonisolated public struct WorldspaceCellRange: Equatable, Sendable {
    /// The first cell on each axis, included.
    public let minimum: SIMD2<Int32>
    /// The cell after the last on each axis, not included.
    public let end: SIMD2<Int32>

    static let cellSize: Float = 4096

    public init(boundsMin: SIMD2<Float>, boundsMax: SIMD2<Float>) {
        minimum = Self.cell(of: boundsMin)
        end = Self.cell(of: boundsMax)
    }

    /// Whether the cell holding `position` is one the search walks.
    public func contains(_ position: SIMD3<Float>) -> Bool {
        let cell = Self.cell(of: SIMD2(position.x, position.y))
        return all(cell .>= minimum) && all(cell .< end)
    }

    private static func cell(of point: SIMD2<Float>) -> SIMD2<Int32> {
        let floored = (point / cellSize).rounded(.down)
        let limit = Float(Int32.max)
        return SIMD2(
            Int32(simd_clamp(floored.x, -limit, limit)), Int32(simd_clamp(floored.y, -limit, limit))
        )
    }
}

/// Each worldspace's cell range, by FormID and by editor ID.
nonisolated public struct WorldspaceCellRanges: Sendable {
    public private(set) var byWorldspace: [ResolvedFormID: WorldspaceCellRange] = [:]
    private var byEditorID: [String: WorldspaceCellRange] = [:]
    private var identities: [String: ResolvedFormID] = [:]

    /// The minimum of every plugin's `NAM0` and the maximum of every `NAM9`. A worldspace
    /// with no bounds in any plugin has no range.
    public init(index: RecordIndex) {
        var joined: [ResolvedFormID: JoinedBounds] = [:]
        for definition in index.definitions(of: "WRLD") {
            guard
                let world = attempt({
                    try Worldspace(record: definition.record, localized: definition.localized)
                }),
                let id = index.resolvedID(
                    FormID(definition.record.formID),
                    fromPlugin: definition.sourcePlugin
                )
            else { continue }
            var entry = joined[id] ?? JoinedBounds()
            if let low = world.details.boundsMin {
                entry.low = entry.low.map { simd_min($0, low) } ?? low
            }
            if let high = world.details.boundsMax {
                entry.high = entry.high.map { simd_max($0, high) } ?? high
            }
            entry.name = world.editorID ?? entry.name
            joined[id] = entry
        }
        for (id, entry) in joined {
            if let name = entry.name {
                identities[name.lowercased()] = id
            }
            guard let low = entry.low, let high = entry.high else { continue }
            let range = WorldspaceCellRange(boundsMin: low, boundsMax: high)
            byWorldspace[id] = range
            if let name = entry.name {
                byEditorID[name.lowercased()] = range
            }
        }
    }

    private struct JoinedBounds {
        var low: SIMD2<Float>?
        var high: SIMD2<Float>?
        var name: String?
    }

    /// The worldspace with this editor ID, with a range or not.
    public func worldspace(editorID: String) -> ResolvedFormID? {
        identities[editorID.lowercased()]
    }

    public func range(editorID: String) -> WorldspaceCellRange? {
        byEditorID[editorID.lowercased()]
    }
}
