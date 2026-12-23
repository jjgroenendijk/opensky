// The navmesh route map of the whole load order, from every plugin's NAVI record.

import OpenSkyFormatsCore
import OpenSkyFormatsESM

nonisolated extension PlacedRecordLookup {
    /// A later plugin's entry for a navmesh replaces an earlier one, and its `NVSI` list
    /// removes navmeshes of its masters.
    public func navmeshRoutes() -> NavmeshRouteMap {
        LoadOrderMaps(index: index).navmeshRoutes()
    }
}

nonisolated extension PlacedRecordLookup.LoadOrderMaps {
    func navmeshRoutes() -> NavmeshRouteMap {
        var infos: [FormID: NavmeshInfo] = [:]
        var pathing = NavmeshPreferredPathing(paths: [], roadMarkers: [:])
        for plugin in index.plugins {
            guard let group = plugin.file.topGroup(of: "NAVI") else { continue }
            var skipped = SkippedRecords()
            for case let .record(record) in skipped.children(of: group)
                where record.type == "NAVI" && !record.isDeleted
            {
                guard
                    let map = attempt({ try plugin.decode { try NavmeshInfoMap(record: record) } })
                else { continue }
                if !map.preferredPathing.paths.isEmpty {
                    pathing = map.preferredPathing
                }
                for info in map.infos {
                    infos[info.navmesh] = info
                }
                for navmesh in map.deletedNavmeshes {
                    infos.removeValue(forKey: navmesh)
                }
            }
        }
        var doors: [FormID: NavmeshRouteDoor] = [:]
        for door in Set(infos.values.flatMap(\.doors)) {
            guard
                let found = index.record(withFormID: door), found.record.type == "REFR",
                !found.record.isDeleted,
                let reference = attempt({ try found.decode(PlacedReference.init(record:)) }),
                let link = reference.teleportDestination
            else { continue }
            doors[door] = NavmeshRouteDoor(
                position: reference.placement.position, destination: link.door,
                arrival: link.placement.position
            )
        }
        return NavmeshRouteMap(
            nodes: infos.values.filter { !$0.isDropped }.map(NavmeshRouteNode.init(info:)),
            doors: doors, pathing: pathing
        )
    }
}
