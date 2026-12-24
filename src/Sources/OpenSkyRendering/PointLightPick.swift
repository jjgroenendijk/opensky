// Point light choice without a sort: the nearest lights to a point, and the lights that
// reach a draw. The renderer keeps one pick per draw sphere until the scene changes,
// because cell lights do not move.

import OpenSkyRenderCore
import simd

/// Up to `capacity` scene point lights by index, nearest first.
nonisolated public struct PointLightPick: Equatable, Sendable {
    public static let capacity = 8
    public fileprivate(set) var count = 0
    public fileprivate(set) var indices = SIMD8<Int32>(repeating: -1)
    var isEmpty: Bool { indices[0] < 0 }
}

nonisolated extension RenderScene {
    /// Top-k by squared distance in fixed storage. Equal distances keep scene order.
    /// A scene with no more lights than `limit` keeps them all, in scene order.
    public func nearestPointLightPick(to position: SIMD3<Float>, limit: Int) -> PointLightPick {
        let limit = min(max(limit, 0), PointLightPick.capacity)
        var pick = PointLightPick()
        guard pointLights.count > limit else {
            pick.count = pointLights.count
            for index in pointLights.indices {
                pick.indices[index] = Int32(index)
            }
            return pick
        }
        guard limit > 0 else { return pick }
        var distances = SIMD8<Float>(repeating: .infinity)
        for (index, light) in pointLights.enumerated() {
            let distance = simd_length_squared(light.position - position)
            guard pick.count < limit || distance < distances[limit - 1] else { continue }
            var slot = min(pick.count, limit - 1)
            while slot > 0, distances[slot - 1] > distance {
                distances[slot] = distances[slot - 1]
                pick.indices[slot] = pick.indices[slot - 1]
                slot -= 1
            }
            distances[slot] = distance
            pick.indices[slot] = Int32(index)
            pick.count = min(pick.count + 1, limit)
        }
        return pick
    }
}

nonisolated extension [RenderPointLight] {
    /// The first `limit` lights whose sphere reaches a draw's bound sphere (xyz centre, w
    /// radius).
    func reaching(_ sphere: SIMD4<Float>, limit: Int) -> [RenderPointLight] {
        let center = SIMD3(sphere.x, sphere.y, sphere.z)
        return Array(lazy.filter {
            simd_distance($0.position, center) - Swift.max(sphere.w, 0) < $0.radius
        }.prefix(Swift.max(limit, 0)))
    }
}

nonisolated extension RenderScene {
    /// The lights whose sphere reaches a draw's bound sphere, as the game tests them
    /// (docs/skyrim/rendering/surface-shading.md#the-games-lit-surface). OpenSky's draws group
    /// many objects, so it keeps the lights that cover the most:
    /// (distance - bound radius) / light radius, smallest first, ties in scene order.
    /// `landscape` drops the lights that skip the land; `room` drops the portal-strict
    /// lights whose room and portal neighbours do not hold it.
    public func reachingPointLightPick(
        center: SIMD3<Float>, boundRadius: Float, limit: Int,
        landscape: Bool = false, room: UInt32? = nil
    ) -> PointLightPick {
        let room = room ?? RoomPortalGraph.noRoom
        let limit = min(max(limit, 0), PointLightPick.capacity)
        var pick = PointLightPick()
        guard limit > 0 else { return pick }
        var keys = SIMD8<Float>(repeating: .infinity)
        for (index, light) in pointLights.enumerated() {
            let gap = simd_length(light.position - center) - max(boundRadius, 0)
            guard
                gap < light.radius, !landscape || light.lightsLandscape,
                !light.portalStrict || portalReaches(from: light.position, to: room)
            else { continue }
            let key = gap / light.radius
            guard pick.count < limit || key < keys[limit - 1] else { continue }
            var slot = min(pick.count, limit - 1)
            while slot > 0, keys[slot - 1] > key {
                keys[slot] = keys[slot - 1]
                pick.indices[slot] = pick.indices[slot - 1]
                slot -= 1
            }
            keys[slot] = key
            pick.indices[slot] = Int32(index)
            pick.count = min(pick.count + 1, limit)
        }
        return pick
    }
}

nonisolated extension RenderScene {
    /// True when `room` is the light's room or joins it through a portal; true when either
    /// lies in no single room, because nothing then limits the light.
    func portalReaches(from position: SIMD3<Float>, to room: UInt32) -> Bool {
        guard
            let rooms, room != RoomPortalGraph.noRoom, rooms.rooms.indices.contains(Int(room)),
            let own = rooms.rooms.indices.first(where: { rooms.rooms[$0].contains(position) })
        else { return true }
        let target = Int(room)
        return own == target
            || rooms.portals.contains { portal in
                let ends = (Int(portal.rooms.x), Int(portal.rooms.y))
                return ends == (own, target) || ends == (target, own)
            }
    }
}
