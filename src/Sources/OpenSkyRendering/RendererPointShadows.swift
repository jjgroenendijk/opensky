// Shadows of the shadow-casting lights. The lights nearest the camera each draw into a slice of
// their own: a spot one perspective view, a hemisphere one paraboloid, an omni light two. The scene
// shader compares (docs/skyrim/rendering/shadows.md#point-light-shadows).

import Metal
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

/// One slice for each shadow light, built the first time one is in reach.
final class PointShadowResources {
    let map: any MTLTexture

    /// `side` is the shadow map resolution setting.
    init?(device: any MTLDevice, side: Int) {
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DArray
        descriptor.pixelFormat = .depth32Float
        descriptor.width = side
        descriptor.height = side
        descriptor.arrayLength = ShadowConstant.pointLightCount.rawValue
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        guard let map = device.makeTexture(descriptor: descriptor) else { return nil }
        map.label = "PointLightShadows"
        self.map = map
    }
}

/// The shadow lights one frame drew: scene light index to its slice.
struct PointShadowFrame {
    var slices: [Int: Int] = [:]

    /// The `PointLightUniform.shadow` of scene light `index`; x is -1 without views.
    func uniform(sceneIndex index: Int?, light: RenderPointLight) -> SIMD4<Float> {
        guard let index, let slice = slices[index] else { return SIMD4(-1, 0, 0, 0) }
        guard case let .spot(spot) = light.shadowShape else {
            return SIMD4(Float(slice), 0, 0, 0)
        }
        let near = PointShadowMath.spotNear(spot.nearClip)
        return SIMD4(
            Float(slice), near, PointShadowMath.farPlane(radius: light.radius, near: near), 0
        )
    }

    /// The `PointLightUniform.shadowAxis`: the axis and the shape code.
    static func axis(of light: RenderPointLight) -> SIMD4<Float> {
        switch light.shadowShape {
        case let .omni(axes): SIMD4(axes.forward, 0)
        case let .hemisphere(axes): SIMD4(axes.forward, light.castsShadows ? 1 : 0)
        case let .spot(spot): SIMD4(spot.forward, light.castsShadows ? 2 : 0)
        }
    }

    /// The `PointLightUniform.shadowUp`; a spot's view derives its own.
    static func up(of light: RenderPointLight) -> SIMD4<Float> {
        switch light.shadowShape {
        case let .omni(axes), let .hemisphere(axes): SIMD4(axes.up, 0)
        case .spot: SIMD4(0, 0, 1, 0)
        }
    }

    /// The stored bias times this is a share of the depth a view stores.
    static let biasScale: Float = 0.00025

    /// The `PointLightUniform.shadowCone`: the spot's cone, the depth bias in the
    /// view's depth (docs/skyrim/rendering/shadows.md#the-depth-bias), and the distance the light
    /// fades out by,
    /// 0 when it does not fade.
    static func cone(of light: RenderPointLight, shadowDistance: Float) -> SIMD4<Float> {
        let fade = light.castsShadows && !light.neverFades ? shadowDistance : 0
        let bias = light.shadowDepthBias * Self.biasScale
        guard light.castsShadows, case let .spot(spot) = light.shadowShape else {
            return SIMD4(0, 1, bias, fade)
        }
        return SIMD4(tan(spot.halfAngle), spot.edgeExponent, bias, fade)
    }
}

extension Renderer {
    /// The shadow lights the last frame drew views for.
    public var pointShadowLightCount: Int {
        pointShadows.slices.count
    }

    /// The shadow distance of the scene on screen: an interior has its own.
    var shadowReach: Float {
        activeLighting == nil
            ? shadowSettings.distance ?? PointShadowMath.outdoorShadowDistance : PointShadowMath
            .interiorShadowDistance
    }

    /// The views of each picked shadow light; records the picks for the light uniforms.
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
            limit: ShadowConstant.pointLightCount.rawValue, shadowDistance: shadowReach
        ) { light in
            let extent = SIMD3(repeating: light.radius)
            return frustum.intersects(min: light.position - extent, max: light.position + extent)
        }
        guard !picked.isEmpty, pointShadowResources() != nil else { return [] }
        var views: [AuxiliaryShadowView] = []
        for (slice, index) in picked.enumerated() {
            let light = lights[index]
            pointShadows.slices[index] = slice
            views += pointShadowViews(of: light, slice: slice)
        }
        return views
    }

    private func pointShadowViews(
        of light: RenderPointLight, slice: Int
    ) -> [AuxiliaryShadowView] {
        let position = light.animated(
            by: activeLightAnimations,
            brightness: frameInput.instancePoses.lightBrightness[light.reference]
        ).position
        func view(_ matrix: float4x4, _ paraboloid: PointShadowParaboloid?) -> AuxiliaryShadowView {
            AuxiliaryShadowView(
                slice: slice, viewProjection: matrix, excluding: [],
                drawsTerrain: effects.loadingCover == nil, target: .pointLights,
                paraboloid: paraboloid,
                choice: .reach(ShadowReach(centre: position, radius: light.radius))
            )
        }
        if case let .spot(spot) = light.shadowShape {
            return [view(spot.viewProjection(light: position, radius: light.radius), nil)]
        }
        return light.shadowShape.paraboloids.map {
            view($0.shares(light: position, radius: light.radius), $0)
        }
    }

    /// The slices, built and made resident on first use and again when the shadow map resolution
    /// changes; nil when the device refuses them.
    private func pointShadowResources() -> PointShadowResources? {
        let side = shadow.map.width
        if let pointShadowMap, pointShadowMap.map.width == side {
            return pointShadowMap
        }
        guard !pointShadowUnavailable else { return nil }
        guard let resources = PointShadowResources(device: device, side: side) else {
            pointShadowUnavailable = true
            return nil
        }
        if let pointShadowMap {
            retireAllocations([pointShadowMap.map])
        }
        residencySet.addAllocation(resources.map)
        residencySet.commit()
        pointShadowMap = resources
        return resources
    }
}

extension Renderer {
    /// Whether this frame's shadow view draws the instance.
    func casts(_ instance: DrawInstance, in context: ShadowCascadeContext) -> Bool {
        guard instance.isInside(context.frustum) else { return false }
        // The sun ignores the fade of debris.
        let own = context.isParaboloid ? max(instance.fadeOut, instance.alphaFade) : 0
        return LightCasterRule.casts(
            distance: distanceFade(of: instance), others: [skyStaticFade(of: instance), own],
            isParaboloid: context.isParaboloid
        )
    }
}
