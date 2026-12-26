// Focus shadows: the actors nearest the camera each get a small sun-shadow map in the
// auxiliary array, which only that actor draws into and reads
// (docs/skyrim/rendering/shadows.md#the-actors-own-map).

import OpenSkyFormatsCore
import OpenSkyRenderCore
import OpenSkyShaderTypes
import simd

/// The focus views one frame drew.
struct FocusShadowFrame {
    var views: [float4x4] = []
    var strengths = SIMD4<Float>(repeating: 0)
    var extents = SIMD4<Float>(repeating: 1)
    /// The actor of each view.
    var owners: [UInt32] = []

    /// One of the frame uniforms' four matrices; identity pads the unused ones.
    func view(_ index: Int) -> float4x4 {
        index < views.count ? views[index] : matrix_identity_float4x4
    }

    /// `InstanceTransform.surfaceFade.y`: the actor's view plus 1, or 0 without one.
    func slot(of owner: UInt32) -> Float {
        guard owner != 0, let index = owners.firstIndex(of: owner) else { return 0 }
        return Float(index + 1)
    }
}

extension Renderer {
    /// One view per focused actor, in slices 0 up to `ShadowConstantFocusCount`.
    func focusViews() -> [AuxiliaryShadowView] {
        let count = min(max(focusShadowCount, 0), ShadowConstant.focusCount.rawValue)
        guard count > 0 else { return [] }
        let picks = FocusShadowMath.pick(
            focusShadowTargets(), viewer: frameInput.view.position, count: count,
            resolution: shadowSettings.resolution
        )
        var frame = FocusShadowFrame()
        let views = picks.enumerated().map { slice, pick in
            let target = pick.target
            let matrix = FocusShadowMath.viewProjection(
                bounds: target.bounds, sunDirection: shadowSun.current
            )
            let extent = min(Float(pick.size) / Float(AuxiliaryShadowResources.size), 1)
            frame.views.append(matrix)
            frame.strengths[slice] = pick.strength
            frame.extents[slice] = extent
            frame.owners.append(target.owner)
            return AuxiliaryShadowView(
                slice: slice, viewProjection: matrix,
                excluding: RenderLayer.all.subtracting(.actors), drawsTerrain: false,
                extent: extent, choice: .owner(target.owner)
            )
        }
        focusShadows = frame
        return views
    }

    /// Each drawn actor's world bounds, merged over its meshes.
    private func focusShadowTargets() -> [FocusShadowTarget] {
        var bounds: [UInt32: ModelBounds] = [:]
        for list in [
            frameDrawGroups.shadowOpaqueCasters,
            frameDrawGroups.shadowAlphaTestedCasters
        ] {
            for index in list.casters where list.groups[index].layer.contains(.actors) {
                for placed in list.groups[index].instances where placed.owner != 0 {
                    guard let own = drawn(placed).bounds else { continue }
                    if let merged = bounds[placed.owner] {
                        bounds[placed.owner] = merged.union(own)
                    } else {
                        bounds[placed.owner] = own
                    }
                }
            }
        }
        var targets: [FocusShadowTarget] = []
        targets.reserveCapacity(bounds.count)
        for (owner, box) in bounds {
            targets.append(FocusShadowTarget(owner: owner, bounds: box))
        }
        return targets
    }
}
