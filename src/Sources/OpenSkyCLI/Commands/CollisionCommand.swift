// `collision`: production NIF collision sweep for every unique model path in
// one exterior cell. Engine owns discovery/decoding/acceptance; CLI owns only
// option parsing and stable diagnostics.

import Foundation
import Metal
import OpenSkyCells
import OpenSkyCLIArguments
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyPhysics

enum CollisionCommand {
    static func run(context: CLIContext, arguments: CollisionArguments) throws {
        let worldspace = arguments.grid.worldspace
            ?? FirstRenderCell.worldspaceEditorID
        let gridX = arguments.grid.x ?? FirstRenderCell.gridX
        let gridY = arguments.grid.y ?? FirstRenderCell.gridY
        let radius = arguments.radius

        let loadOrder = try context.loadOrder().plugins
        let materials = MaterialTypeIndex(loadOrder: loadOrder)
        let result = try NIFCollisionSweep.run(
            loadOrder: loadOrder,
            fileSystem: context.makeFileSystem(),
            worldspaceEditorID: worldspace,
            cell: CellCoordinate(x: gridX, y: gridY)
        )
        print(
            "[INFO] collision sweep \(worldspace) (\(gridX),\(gridY)): "
                + "\(result.modelPaths.count) unique models"
        )
        for report in result.reports {
            printReport(report, materials: materials)
        }
        print(
            "[INFO] \(result.collisionBearingModelCount) collision-bearing models; "
                + (result.passesAcceptance ? "acceptance passed" : "acceptance failed")
        )
        guard result.passesAcceptance else {
            throw CLIError.failure("collision sweep found missing or unsupported geometry")
        }

        guard
            let device = MTLCreateSystemDefaultDevice(),
            device.supportsFamily(.metal4)
        else {
            throw CLIError.failure("no Metal 4 GPU available")
        }
        let builder = try RenderCommand.makeBuilder(context: context, device: device)
        let grid = try CellCollisionGridProbe.run(
            builder: builder,
            worldspaceEditorID: worldspace,
            center: CellCoordinate(x: gridX, y: gridY),
            radius: radius
        )
        if let column = arguments.column {
            printColumn(grid, at: column)
        }
        try printGrid(grid)
    }

    /// Each shape whose bounds hold the vertical line through `point`, highest top first.
    private static func printColumn(_ grid: CellCollisionGridResult, at point: MapPoint) {
        let line = ModelBounds(
            min: SIMD3(point.x, point.y, -columnReach), max: SIMD3(point.x, point.y, columnReach)
        )
        let shapes = grid.entries.flatMap { entry in
            (entry.collision?.candidates(overlapping: line) ?? []).map { (entry.coordinate, $0) }
        }.sorted { $0.1.bounds.max.z > $1.1.bounds.max.z }
        print("[INFO] column (\(format(point.x)), \(format(point.y))): \(shapes.count) shapes")
        for (cell, shape) in shapes {
            print(
                "  ref \(shape.reference) in cell (\(cell.x),\(cell.y)): "
                    + "z \(format(shape.bounds.min.z)) to \(format(shape.bounds.max.z)), "
                    + "\(shape.triangleCount) triangles"
            )
        }
    }

    /// Far above and below any ground in the game.
    private static let columnReach: Float = 1_000_000

    private static func printGrid(_ grid: CellCollisionGridResult) throws {
        for entry in grid.entries {
            let label = "cell (\(entry.coordinate.x),\(entry.coordinate.y))"
            guard let collision = entry.collision else {
                print("\(label): void")
                continue
            }
            let stats = collision.stats
            unsafe print(String(
                format: "\(label): %d shapes, %d triangles, %.2f ms, %.1f KiB",
                stats.shapeCount,
                stats.triangleCount,
                collision.buildDurationMS,
                Double(stats.estimatedBytes) / 1024
            ))
        }
        let stats = grid.stats
        print(
            "[INFO] collision grid: \(grid.entries.count) cells (\(grid.voidCellCount) void), "
                + "\(stats.shapeCount) shapes, \(stats.triangleCount) triangles, "
                + "\(stats.filteredBodyCount) filtered bodies, "
                + "\(stats.loadFailureCount) load failures"
        )
        guard grid.passesAcceptance else {
            throw CLIError.failure("collision grid found load, decode, or unsupported failures")
        }
    }

    private static func printReport(
        _ report: NIFCollisionAssetReport,
        materials: MaterialTypeIndex
    ) {
        print("model \(report.path)")
        if let failure = report.loadFailure {
            print("  load failure: \(failure)")
            return
        }
        print(
            "  roots \(report.collisionRootCount), bodies \(report.bodyCount), "
                + "shapes \(report.shapeCount), triangles \(report.triangleCount), "
                + "filtered bodies \(report.filteredBodyCount)"
        )
        print("  unsupported: \(histogram(report.unsupportedReachableBlocks))")
        print("  decode failures: \(report.decodeFailures.count)")
        for failure in report.decodeFailures {
            print("    block \(failure.block): \(failure.message)")
        }
        print("  materials: \(materialSummary(report.shapeMaterials, in: materials))")
        print("  collision bounds: \(bounds(report.collisionBounds))")
        print("  render bounds: \(bounds(report.renderBounds))")
    }

    /// Each Havok material the shapes name, resolved to its MATT. An
    /// unresolved value prints raw so it stays visible.
    private static func materialSummary(
        _ counts: [UInt32: Int],
        in materials: MaterialTypeIndex
    ) -> String {
        guard !counts.isEmpty else { return "none" }
        return counts.sorted { $0.key < $1.key }
            .map { value, count in
                let name = materials.material(forHavokMaterial: value)
                    .map(materials.describe) ?? "unresolved \(value)"
                return "\(name) \(count)"
            }
            .joined(separator: ", ")
    }

    private static func histogram(_ values: [String: Int]) -> String {
        guard !values.isEmpty else { return "none" }
        return values.sorted(by: { $0.key < $1.key })
            .map { "\($0.key) \($0.value)" }
            .joined(separator: ", ")
    }

    private static func bounds(_ value: ModelBounds?) -> String {
        guard let value else { return "none" }
        return "min (\(format(value.min.x)), \(format(value.min.y)), \(format(value.min.z))) "
            + "max (\(format(value.max.x)), \(format(value.max.y)), \(format(value.max.z)))"
    }

    private static func format(_ value: Float) -> String {
        unsafe String(format: "%.3f", value)
    }
}
