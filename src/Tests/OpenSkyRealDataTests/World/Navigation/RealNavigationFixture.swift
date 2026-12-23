// The real-install exterior-to-interior navigation route, shared by the
// movement evidence suite and the M16 gate so both walk the same corridor. It
// locates records by FormID and returns live values; nothing is committed.

import Foundation
@testable import OpenSkyAIPackages
@testable import OpenSkyCells
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsESM
@testable import OpenSkyGameData
@testable import OpenSkyNavigation
@testable import OpenSkyRenderCore
import OpenSkyWorldFixtures
import OpenSkyWorldInterface
import simd
import Testing

/// One located cell's children group, which is all the navmesh collector needs.
struct RealLocatedCell {
    let children: ESMGroup
}

/// The Chillfurrow Farm route: the exterior cell, the interior cell, and the
/// paired door between them.
struct RealNavigationRoute {
    /// `var` because `findPath` reconciles and remembers as it queries.
    var graph: RuntimeNavigationGraph
    /// Both cells together, which the game never loads, for the cell a point lies in.
    let bothCells: RuntimeNavigationGraph
    /// Where a walk starts, on the exterior side.
    let start: SIMD3<Float>
    /// Where it ends, 96 units inside the farmhouse.
    let target: SIMD3<Float>

    var query: NavigationPathQuery {
        var query = NavigationPathQuery(start: start, target: target)
        query.targetSpace = .interior(WalkPathRoute.farmInterior)
        return query
    }
}

@MainActor
enum RealNavigationFixture {
    /// Builds the exterior graph, the route map through the door, and the two ends.
    static func route(root: GameDataRoot) throws -> RealNavigationRoute {
        let file = try ESMFile(url: root.dataURL.appending(path: "Skyrim.esm"))
        let localized = (try? file.pluginHeader().isLocalized) ?? false
        let exterior = try #require(exteriorFarmCell(in: file, localized: localized))
        let interior = try #require(interiorFarmCell(in: file, localized: localized))
        let exteriorDoor = try door(WalkPathRoute.farmDoor, in: file)
        let interiorDoor = try door(WalkPathRoute.interiorDoor, in: file)

        let farm = scene(
            location: .exterior(WalkPathRoute.farmCell), cell: exterior, door: exteriorDoor
        )
        let house = scene(
            location: .interior(WalkPathRoute.farmInterior), cell: interior, door: interiorDoor
        )
        var graph = RuntimeNavigationGraph()
        graph.setCell(.exterior(WalkPathRoute.farmCell), scene: farm)
        var bothCells = graph
        bothCells.setCell(.interior(WalkPathRoute.farmInterior), scene: house)
        graph.routes = NavmeshRouteMap(
            nodes: nodes(of: farm, at: .exterior(
                world: FormID(0x3C), x: WalkPathRoute.farmCell.x, y: WalkPathRoute.farmCell.y
            )) + nodes(of: house, at: .interior(cell: WalkPathRoute.farmInterior)),
            doors: [exteriorDoor, interiorDoor].reduce(into: [:]) { doors, door in
                guard let link = door.teleportDestination else { return }
                doors[door.formID] = NavmeshRouteDoor(
                    position: door.placement.position, destination: link.door,
                    arrival: link.placement.position
                )
            }
        )
        let arrival = try #require(exteriorDoor.teleportDestination).placement
        let target = arrival.position + SIMD3(
            cosf(arrival.rotation.z), sinf(arrival.rotation.z), 0
        ) * 96
        return RealNavigationRoute(
            graph: graph,
            bothCells: bothCells,
            start: SIMD3(WalkPathRoute.exteriorReturn, exteriorDoor.placement.position.z),
            target: target
        )
    }

    private static func nodes(
        of scene: CellScene, at location: NavmeshLocation
    ) -> [NavmeshRouteNode] {
        scene.navmeshes.map { navmesh in
            var node = NavmeshRouteNode(navmesh: navmesh.formID, location: location)
            let vertices = navmesh.geometry.vertices
            node.centre = vertices.reduce(.zero, +) / Float(max(vertices.count, 1))
            node.edgeLinks = Array(Set(navmesh.geometry.edgeLinks.map(\.navmesh)))
                .sorted { $0.rawValue < $1.rawValue }
            node.doors = navmesh.geometry.doorLinks.map(\.door)
            return node
        }
    }

    /// The mover's world over one located path: ground sampled from the
    /// corridor's own waypoints, nothing in the way, and the real graph's cell
    /// answer so the door hand-off is produced rather than announced.
    static func movementWorld(
        path: NavigationPath,
        graph: RuntimeNavigationGraph
    ) -> NPCMovementWorld {
        NPCMovementWorld(
            sampleGround: { position in
                let nearest = path.waypoints.min {
                    simd_distance_squared(SIMD2($0.x, $0.y), position)
                        < simd_distance_squared(SIMD2($1.x, $1.y), position)
                }
                return nearest.map {
                    TerrainGroundSample(height: $0.z, normal: SIMD3(0, 0, 1))
                }
            },
            collisionQuery: { _ in [] },
            repath: { _ in .miss(.disconnected) },
            cellAt: { graph.cell(at: $0) }
        )
    }

    // MARK: - Locating

    static func exteriorFarmCell(in file: ESMFile, localized: Bool) -> RealLocatedCell? {
        guard let top = file.topGroup(of: "WRLD"), let children = try? top.children() else {
            return nil
        }
        var tamriel: UInt32?
        for child in children {
            switch child {
            case let .record(record) where record.type == "WRLD":
                let world = try? Worldspace(record: record, localized: localized)
                tamriel = world?.editorID == FirstRenderCell.worldspaceEditorID
                    ? record.formID : nil
            case let .group(group)
                where group.kind == .worldChildren && group.parentFormID == tamriel:
                return findCell(in: group, localized: localized) { cell in
                    cell.grid.map {
                        $0.x == WalkPathRoute.farmCell.x && $0.y == WalkPathRoute.farmCell.y
                    } ?? false
                }
            default:
                break
            }
        }
        return nil
    }

    static func interiorFarmCell(in file: ESMFile, localized: Bool) -> RealLocatedCell? {
        guard let top = file.topGroup(of: "CELL") else { return nil }
        return findCell(in: top, localized: localized) {
            $0.formID == WalkPathRoute.farmInterior
        }
    }

    static func findCell(
        in group: ESMGroup,
        localized: Bool,
        matches: (Cell) -> Bool
    ) -> RealLocatedCell? {
        guard let children = try? group.children() else { return nil }
        for (index, child) in children.enumerated() {
            switch child {
            case let .record(record) where record.type == "CELL":
                guard
                    let cell = try? Cell(record: record, localized: localized),
                    matches(cell),
                    children.indices.contains(index + 1),
                    case let .group(cellChildren) = children[index + 1],
                    cellChildren.kind == .cellChildren,
                    cellChildren.parentFormID == record.formID
                else { continue }
                return RealLocatedCell(children: cellChildren)
            case let .group(nested):
                if let found = findCell(in: nested, localized: localized, matches: matches) {
                    return found
                }
            default:
                break
            }
        }
        return nil
    }

    static func door(_ formID: FormID, in file: ESMFile) throws -> PlacedReference {
        let record = try #require(ESMWalk.record(withFormID: formID.rawValue, in: file))
        return try PlacedReference(record: record)
    }

    static func scene(
        location: CellSceneLocation,
        cell: RealLocatedCell,
        door: PlacedReference
    ) -> CellScene {
        let placed = door.teleportDestination.map {
            PlacedDoor(reference: door.formID, position: door.placement.position, destination: $0)
        }
        return CellStreamerFixture.cellScene(
            location: location,
            doors: placed.map { [$0] } ?? [],
            navmeshes: CellSceneBuilder.CellReferenceBuilder.collectNavmeshes(in: cell.children)
        )
    }
}
