// Depth views beside the sun cascades: the precipitation occlusion view and the focus
// shadows. They render the shadow casters into a second, smaller depth array with
// rings of their own, culled on the CPU. The array is built the first time an option
// needs it, so a player with both options off pays nothing.

import Metal
import OpenSkyFormatsCore
import OpenSkyRenderCore
import OpenSkyRenderResources
import OpenSkyShaderTypes
import simd

/// One frame slot's share of the auxiliary instance and draw rings.
struct AuxiliaryShadowRings {
    let instances: any MTLBuffer
    let instanceLimit: Int
    let draws: any MTLBuffer
    let drawLimit: Int
}

/// The auxiliary depth array and its rings. Views past the ring limits drop casters.
final class AuxiliaryShadowResources {
    /// Room for the shadow lights too: up to 8 views in an interior.
    static let instanceLimit = 32768
    static let drawLimit = 8192
    static let size = ShadowConstant.auxiliarySize.rawValue

    let map: any MTLTexture
    let rings: AuxiliaryShadowRings

    init?(device: any MTLDevice) {
        let descriptor = MTLTextureDescriptor()
        descriptor.textureType = .type2DArray
        descriptor.pixelFormat = .depth32Float
        descriptor.width = Self.size
        descriptor.height = Self.size
        descriptor.arrayLength = ShadowConstant.auxiliarySliceCount.rawValue
        descriptor.usage = [.renderTarget, .shaderRead]
        descriptor.storageMode = .private
        let frames = GPUFactory.maxFramesInFlight
        guard
            let map = device.makeTexture(descriptor: descriptor),
            let instances = device.makeBuffer(
                length: Self.instanceLimit * frames * MemoryLayout<InstanceTransform>.stride,
                options: .storageModeShared
            ),
            let draws = device.makeBuffer(
                length: Self.drawLimit * frames * Renderer.alignedDrawUniformsSize,
                options: .storageModeShared
            )
        else { return nil }
        map.label = "AuxiliaryShadowViews"
        instances.label = "AuxiliaryShadowInstances"
        draws.label = "AuxiliaryShadowDraws"
        self.map = map
        rings = AuxiliaryShadowRings(
            instances: instances, instanceLimit: Self.instanceLimit,
            draws: draws, drawLimit: Self.drawLimit
        )
    }

    var allocations: [any MTLAllocation] {
        [map, rings.instances, rings.draws]
    }
}

/// The array an auxiliary view draws into.
enum AuxiliaryShadowTarget {
    case auxiliary
    case pointLights
}

/// One auxiliary view this frame: its slice and its world-to-clip matrix.
struct AuxiliaryShadowView {
    let slice: Int
    let viewProjection: float4x4
    /// Layers left out.
    let excluding: RenderLayer
    let drawsTerrain: Bool
    var target = AuxiliaryShadowTarget.auxiliary
    /// The share of the slice's side the view draws into, from its top-left corner.
    var extent: Float = 1
    /// A paraboloid view of a shadow light, which draws into its part of the slice.
    var paraboloid: PointShadowParaboloid?
    /// The only casters the view draws; nil draws all of them. Views in a row with one choice
    /// share one caster list.
    var choice: ShadowCasterChoice?
}

/// What one auxiliary view draws of the shadow casters.
nonisolated enum ShadowCasterChoice: Equatable {
    /// What a point light's sphere touches.
    case reach(ShadowReach)
    /// The one actor a focus shadow belongs to.
    case owner(UInt32)
    /// The lit shapes that stop rain (docs/skyrim/sky/precipitation.md#what-stops-the-rain).
    case rain
}

/// A point light's centre and radius.
nonisolated struct ShadowReach: Equatable {
    let centre: SIMD3<Float>
    let radius: Float
}

/// The shadow groups an auxiliary view draws from.
struct AuxiliaryCasters {
    var opaque: ShadowCasterList
    var alphaTested: ShadowCasterList
}

extension Renderer {
    /// Draws this frame's auxiliary views. False only when an encoder cannot be made.
    func encodeAuxiliaryShadowViews(slot: Int, sunShadows: Bool) -> Bool {
        precipitationOcclusionView = nil
        focusShadows = FocusShadowFrame()
        pointShadows = PointShadowFrame()
        let views = auxiliaryViews(sunShadows: sunShadows)
        guard !views.isEmpty, let resources = auxiliaryShadowResources() else { return true }
        var state = ShadowPassState(
            slot: slot, base: slot * AuxiliaryShadowResources.instanceLimit,
            rings: resources.rings
        )
        var casters = auxiliaryCasters(for: nil)
        var chosen: ShadowCasterChoice?
        for (number, view) in views.enumerated() {
            if view.choice != chosen {
                chosen = view.choice
                casters = auxiliaryCasters(for: view)
            }
            guard let context = auxiliaryContext(for: view, auxiliary: resources.map) else {
                return false
            }
            encodeCasterGroups(
                casters.opaque, list: .opaque, in: context,
                excluding: view.excluding, state: &state
            )
            encodeCasterGroups(
                casters.alphaTested, list: .alphaTested, in: context,
                excluding: view.excluding, state: &state
            )
            if view.drawsTerrain {
                encodeShadowTerrain(in: context, state: &state)
            }
            // The lower half loads the slice that the upper half stored.
            if number == views.count - 1 || view.paraboloid?.part == .upperHalf {
                context.encoder.barrier(
                    afterStages: .fragment,
                    beforeQueueStages: [.vertex, .fragment],
                    visibilityOptions: .device
                )
            }
            context.encoder.endEncoding()
        }
        return true
    }

    /// Opens the view's encoder on its part of the slice; nil when none can be made.
    private func auxiliaryContext(
        for view: AuxiliaryShadowView, auxiliary: any MTLTexture
    ) -> ShadowCascadeContext? {
        let target = view.target == .pointLights ? pointShadowMap?.map : auxiliary
        guard
            let target,
            let encoder = makeShadowEncoder(
                cascade: view.slice, keeping: view.paraboloid?.part == .lowerHalf, target: target
            )
        else { return nil }
        encoder.label = "Auxiliary Shadow View \(view.slice)"
        configureShadowEncoder(encoder)
        if let paraboloid = view.paraboloid {
            limit(encoder, to: paraboloid.rows(side: target.height), width: target.width)
        }
        if view.extent < 1 {
            let side = Double(view.extent) * Double(target.width)
            encoder.setViewport(MTLViewport(
                originX: 0, originY: 0, width: side, height: side, znear: 0, zfar: 1
            ))
        }
        return ShadowCascadeContext(
            cascade: ShadowCascade(
                viewProjection: view.viewProjection, splitNear: 0, splitFar: 0
            ),
            frustum: Frustum(viewProjection: view.viewProjection), encoder: encoder,
            cullView: -1, isParaboloid: view.paraboloid != nil
        )
    }

    /// A paraboloid view draws into its rows only.
    private func limit(
        _ encoder: any MTL4RenderCommandEncoder, to rows: Range<Int>, width: Int
    ) {
        encoder.setViewport(MTLViewport(
            originX: 0, originY: Double(rows.lowerBound), width: Double(width),
            height: Double(rows.count), znear: 0, zfar: 1
        ))
        encoder.setScissorRect(MTLScissorRect(
            x: 0, y: rows.lowerBound, width: width, height: rows.count
        ))
    }

    /// The shadow groups cut down to the instances the view chooses, if it chooses.
    private func auxiliaryCasters(for view: AuxiliaryShadowView?) -> AuxiliaryCasters {
        let groups = AuxiliaryCasters(
            opaque: frameDrawGroups.shadowOpaqueCasters,
            alphaTested: frameDrawGroups.shadowAlphaTestedCasters
        )
        guard let view, let choice = view.choice else { return groups }
        let indices: KeyPath<ShadowCasterList, [Int]> = if choice == .rain {
            \.rainCasters
        } else {
            view.paraboloid == nil ? \.casters : \.lightCasters
        }
        return AuxiliaryCasters(
            opaque: casters(of: groups.opaque, at: indices, choosing: choice),
            alphaTested: casters(of: groups.alphaTested, at: indices, choosing: choice)
        )
    }

    /// Every kept group casts, so each index is a caster.
    private func casters(
        of list: ShadowCasterList, at indices: KeyPath<ShadowCasterList, [Int]>,
        choosing choice: ShadowCasterChoice
    ) -> ShadowCasterList {
        var kept = ShadowCasterList()
        for index in list[keyPath: indices] {
            var inside: [DrawInstance] = []
            for placed in list.groups[index].instances where isChosen(placed, by: choice) {
                inside.append(placed)
            }
            guard !inside.isEmpty else { continue }
            let group = list.groups[index]
            kept.casters.append(kept.groups.count)
            kept.groups.append(DrawGroup(
                mesh: group.mesh, material: group.material, faceMorph: group.faceMorph,
                instances: inside
            ))
        }
        return kept
    }

    private func isChosen(_ placed: DrawInstance, by choice: ShadowCasterChoice) -> Bool {
        switch choice {
        case let .reach(reach): drawn(placed).bounds.map(reach.touches) ?? true
        case let .owner(owner): placed.owner == owner
        case .rain: true
        }
    }

    /// The views the options ask for this frame; records each one for the scene pass.
    private func auxiliaryViews(sunShadows: Bool) -> [AuxiliaryShadowView] {
        var views: [AuxiliaryShadowView] = []
        if precipitationOcclusionEnabled, let view = precipitation.occlusionView {
            let matrix = view.matrix
            precipitationOcclusionView = matrix
            views.append(AuxiliaryShadowView(
                slice: ShadowConstant.precipitationSlice.rawValue, viewProjection: matrix,
                excluding: [.actors, .grass, .treeLOD, .water, .sky, .particles],
                drawsTerrain: false, extent: Self.precipitationOcclusionExtent, choice: .rain
            ))
        }
        if sunShadows {
            views += focusViews()
        }
        return views + pointShadowViews()
    }

    static var precipitationOcclusionExtent: Float {
        Float(ShadowConstant.precipitationResolution.rawValue)
            / Float(AuxiliaryShadowResources.size)
    }

    /// The array, built and made resident on first use; nil when the device refuses it.
    private func auxiliaryShadowResources() -> AuxiliaryShadowResources? {
        if let auxiliaryShadow {
            return auxiliaryShadow
        }
        guard !auxiliaryShadowUnavailable else { return nil }
        guard let resources = AuxiliaryShadowResources(device: device) else {
            auxiliaryShadowUnavailable = true
            return nil
        }
        for allocation in resources.allocations {
            residencySet.addAllocation(allocation)
        }
        residencySet.commit()
        auxiliaryShadow = resources
        return resources
    }
}

nonisolated extension ShadowReach {
    /// The sphere overlaps the box: the box point nearest the centre is within the radius.
    func touches(_ bounds: ModelBounds) -> Bool {
        let nearest = simd_clamp(centre, bounds.min, bounds.max)
        return simd_distance_squared(nearest, centre) <= radius * radius
    }
}

nonisolated extension DrawGroup {
    /// Whether the shape hides rain below it. The `Cast_Shadows` flag plays no part.
    var stopsRain: Bool {
        let state = material.drawState
        let terms = ShadingTerm.refraction.rawValue | ShadingTerm.fireRefraction.rawValue
            | ShadingTerm.anisotropicLighting.rawValue
        return state.depthWrite && !state.decal && !state.windWeighted
            && material.effect == nil && !material.waterSurface && !material.alphaBlend
            && material.surface.flags & UInt32(terms) == 0
            && !mesh.isSkinned && mesh.billboard == nil
            && instances.first?.isDistantLand == false
    }
}
