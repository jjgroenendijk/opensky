// The point lights that reach one draw, written into the point light ring.

import Metal
import OpenSkyRenderCore
import OpenSkyShaderTypes
import simd

/// Where one draw's lights sit in the ring. Lights that cast no shadow come first, so
/// an effect-lit shape reads only them.
nonisolated struct PointLightRange: Equatable, Sendable {
    var count = 0
    var unshadowedCount = 0
    var byteOffset = 0
}

/// What a draw is, for the lights that may reach it: the land, and its room.
nonisolated struct PointLightTarget: Hashable, Sendable {
    var landscape = false
    var room = RoomPortalGraph.noRoom
}

nonisolated struct PointLightPickKey: Hashable, Sendable {
    var sphere: SIMD4<Float>
    var target: PointLightTarget
}

/// What the renderer keeps about the scene's point lights between draws and frames.
nonisolated struct PointLightFrame {
    /// The picks of each still draw, per scene.
    var picks: [PointLightPickKey: PointLightPick] = [:]
    var animations = LightAnimationState()
}

extension Renderer {
    /// Selects and writes the point lights whose sphere reaches `sphere` (xyz centre, w
    /// radius) for one draw. A cover and the 3D book are each lit by their own lights only.
    func writePointLights(
        reaching sphere: SIMD4<Float>,
        target: PointLightTarget = PointLightTarget(),
        slot: Int,
        draw: Int
    ) -> PointLightRange {
        let limit = LightingConstant.maxPointLights.rawValue
        let cover = effects.loadingCover
        let pick = cover?.reachingPointLightPick(
            center: SIMD3(sphere.x, sphere.y, sphere.z), boundRadius: sphere.w, limit: limit
        ) ?? pointLightPick(PointLightPickKey(sphere: sphere, target: target), limit: limit)
        let fade = PointLightFade(
            distances: activeLighting.map(\.lightFade) ?? scene.exteriorLightFade
        )
        // Not `camera`, which stays where the last load or teleport put it.
        let viewer = frameInput.view.position
        let lights = activePointLights
        let stride = MemoryLayout<PointLightUniform>.stride
        let first = (slot * drawUniformSlotCapacity + draw) * limit
        let book = effects.bookModel
        let transient = cover == nil
            ? (
                book.isDrawing
                    ? Array(book.lights.prefix(limit))
                    : transientPointLights.reaching(sphere, limit: limit)
            ).map { (light: $0, index: Int?.none) } : []
        let sceneCount = book.isDrawing ? 0 : min(pick.count, limit - transient.count)
        let scenePicks = (0 ..< sceneCount).map {
            let index = Int(pick.indices[$0])
            return (light: lights[index], index: Int?.some(index))
        }
        let picked = transient + scenePicks
        let ordered = picked.filter { !$0.light.castsShadows }
            + picked.filter(\.light.castsShadows)
        for (index, entry) in ordered.enumerated() {
            let light = entry.light
            let live = light.animated(
                by: activeLightAnimations,
                brightness: frameInput.instancePoses.lightBrightness[light.reference]
            )
            let share = entry.index == nil || light.neverFades
                ? 1 : fade.share(light: live.position, radius: light.radius, camera: viewer)
            var uniform = PointLightUniform(
                positionRadius: SIMD4(live.position, light.radius),
                colorFalloff: SIMD4(
                    live.color * share
                        * light.regionTint(regionEmittance),
                    light.falloffExponent
                ),
                shadow: pointShadows.uniform(sceneIndex: entry.index, light: light),
                shadowAxis: PointShadowFrame.axis(of: light),
                shadowUp: PointShadowFrame.up(of: light),
                shadowCone: PointShadowFrame.cone(of: light, shadowDistance: shadowReach)
            )
            unsafe pointLightBuffer.contents().advanced(by: (first + index) * stride)
                .copyMemory(from: &uniform, byteCount: MemoryLayout<PointLightUniform>.size)
        }
        return PointLightRange(
            count: ordered.count,
            unshadowedCount: ordered.count { !$0.light.castsShadows },
            byteOffset: first * stride
        )
    }

    /// Group and terrain centers repeat every frame, so their picks are kept per scene.
    /// Moving centers, such as the player body, would grow the cache, so it has a cap.
    private func pointLightPick(_ key: PointLightPickKey, limit: Int) -> PointLightPick {
        if let cached = lightFrame.picks[key] {
            return cached
        }
        if lightFrame.picks.count >= Self.pointLightPickCacheLimit {
            lightFrame.picks.removeAll(keepingCapacity: true)
        }
        let sphere = key.sphere
        let pick = scene.reachingPointLightPick(
            center: SIMD3(sphere.x, sphere.y, sphere.z), boundRadius: sphere.w, limit: limit,
            landscape: key.target.landscape, room: key.target.room
        )
        lightFrame.picks[key] = pick
        return pick
    }
}
