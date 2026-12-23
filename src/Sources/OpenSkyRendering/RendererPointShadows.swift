// Shadows of the shadow-casting lights. The lights nearest the camera each draw six 90-degree
// cube faces, or one view along a spotlight's axis, into their own slices; the scene shader
// picks the view and compares (docs/skyrim/rendering/shadows.md#point-light-shadows).

import Metal
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

/// The cube face array, built the first time a shadow light is in reach.
final class PointShadowResources {
    let map: any MTLTexture

    init?(device: any MTLDevice) {
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DArray
        descriptor.pixelFormat = .depth32Float
        descriptor.width = PointShadowMath.resolution
        descriptor.height = PointShadowMath.resolution
        descriptor.arrayLength = ShadowConstant.pointLightCount.rawValue
            * ShadowConstant.pointFaceCount.rawValue
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let map = device.makeTexture(descriptor: descriptor) else { return nil }
        map.label = "PointLightShadowFaces"
        self.map = map
    }
}

/// The shadow lights one frame drew: scene light index to its first slice.
struct PointShadowFrame {
    var firstSlices: [Int: Int] = [:]

    /// The `PointLightUniform.shadow` of scene light `index`; x is -1 without views.
    func uniform(sceneIndex index: Int?, light: RenderPointLight) -> SIMD4<Float> {
        guard let index, let slice = firstSlices[index] else { return SIMD4(-1, 0, 0, 0) }
        let near = if case let .spot(spot) = light.shadowShape {
            PointShadowMath.spotNear(spot.nearClip)
        } else {
            PointShadowMath.nearPlane
        }
        return SIMD4(
            Float(slice), near, PointShadowMath.farPlane(radius: light.radius, near: near),
            PointShadowMath.receiverOffset
        )
    }

    /// The `PointLightUniform.shadowAxis`: the axis and the shape code.
    static func axis(of light: RenderPointLight) -> SIMD4<Float> {
        guard light.castsShadows else { return SIMD4(1, 0, 0, 0) }
        return switch light.shadowShape {
        case .omni: SIMD4(1, 0, 0, 0)
        case let .hemisphere(forward): SIMD4(forward, 1)
        case let .spot(spot): SIMD4(spot.forward, 2)
        }
    }

    /// The stored bias times this is a share of the radius.
    static let biasScale: Float = 0.00025

    /// The `PointLightUniform.shadowCone`: the spot's cone, the depth bias in world units
    /// (docs/skyrim/rendering/shadows.md#the-depth-bias), and the distance the light fades out by,
    /// 0 when it does not fade.
    static func cone(of light: RenderPointLight, shadowDistance: Float) -> SIMD4<Float> {
        let fade = light.castsShadows && !light.neverFades ? shadowDistance : 0
        guard light.castsShadows, case let .spot(spot) = light.shadowShape else {
            return SIMD4(0, 1, light.shadowDepthBias * Self.biasScale * light.radius, fade)
        }
        return SIMD4(tan(spot.halfAngle), spot.edgeExponent, light.shadowDepthBias, fade)
    }
}

extension Renderer {
    /// The shadow lights the last frame drew cubes for.
    public var pointShadowLightCount: Int {
        pointShadows.firstSlices.count
    }

    /// The shadow distance of the scene on screen: an interior has its own lighting.
    var pointShadowDistance: Float {
        activeLighting == nil
            ? PointShadowMath.outdoorShadowDistance : PointShadowMath.interiorShadowDistance
    }

    /// Six views for each picked shadow light; records the picks for the light uniforms.
    func pointShadowViews() -> [AuxiliaryShadowView] {
        guard pointLightShadowsEnabled, shadowRenders else { return [] }
        let lights = activePointLights
        let candidates = lights.indices.compactMap { index in
            let light = lights[index]
            return light.castsShadows
                ? PointShadowCandidate(
                    index: index, position: light.position, radius: light.radius,
                    neverFades: light.neverFades
                )
                : nil
        }
        let frustum = Frustum(viewProjection: projectionMatrix * frameInput.view.viewMatrix())
        let picked = PointShadowMath.pick(
            candidates, viewer: frameInput.view.position,
            limit: ShadowConstant.pointLightCount.rawValue, shadowDistance: pointShadowDistance
        ) { light in
            let extent = SIMD3(repeating: light.radius)
            return frustum.intersects(min: light.position - extent, max: light.position + extent)
        }
        guard !picked.isEmpty, pointShadowResources() != nil else { return [] }
        var views: [AuxiliaryShadowView] = []
        for (number, index) in picked.enumerated() {
            let light = lights[index]
            let position = light.animated(at: animationTime, enabled: lightAnimationEnabled)
                .position
            let first = number * ShadowConstant.pointFaceCount.rawValue
            pointShadows.firstSlices[index] = first
            if case let .spot(spot) = light.shadowShape {
                views.append(AuxiliaryShadowView(
                    slice: first,
                    viewProjection: spot.viewProjection(light: position, radius: light.radius),
                    excluding: [], drawsTerrain: effects.loadingCover == nil, target: .pointLights,
                    reach: ShadowReach(centre: position, radius: light.radius)
                ))
                continue
            }
            for face in 0 ..< PointShadowMath.faceCount {
                views.append(AuxiliaryShadowView(
                    slice: first + face,
                    viewProjection: PointShadowMath.viewProjection(
                        light: position, face: face, radius: light.radius
                    ),
                    excluding: [], drawsTerrain: effects.loadingCover == nil, target: .pointLights,
                    reach: ShadowReach(centre: position, radius: light.radius)
                ))
            }
        }
        return views
    }

    /// The face array, built and made resident on first use; nil when the device refuses it.
    private func pointShadowResources() -> PointShadowResources? {
        if let pointShadowMap {
            return pointShadowMap
        }
        guard !pointShadowUnavailable else { return nil }
        guard let resources = PointShadowResources(device: device) else {
            pointShadowUnavailable = true
            return nil
        }
        residencySet.addAllocation(resources.map)
        residencySet.commit()
        pointShadowMap = resources
        return resources
    }
}
