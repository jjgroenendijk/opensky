// Interior lighting: CELL XCLL over LTMP -> LGTM. LIGH/XEMI placements become point
// lights in every cell; exterior scenes keep sun and sky lighting besides them.

import OpenSkyFormatsCore
public import OpenSkyFormatsESM
public import OpenSkyRenderCore
import OpenSkyWorldState
import simd

nonisolated public struct InteriorLightingBuild: Sendable {
    public let lighting: RenderLighting
    public let pointLights: [RenderPointLight]
}

nonisolated extension CellSceneBuilder.CellInteriorLighting {
    nonisolated public func buildInteriorLighting(
        cell: Cell,
        references: [PlacedReference]
    ) -> InteriorLightingBuild? {
        guard cell.isInterior else { return nil }
        let template = cell.lightingTemplate.flatMap {
            lightingTemplateIndexBuildingIfNeeded()[$0.rawValue]?.values
        }
        guard
            let lighting = Self.renderLighting(cell: cell.lighting, template: template)
        else { return nil }
        return InteriorLightingBuild(
            lighting: lighting,
            pointLights: resolvePointLights(references)
        )
    }

    /// The light fade start and end of a worldspace's `LTMP` lighting template, which its
    /// exterior lights fade by; nil without one, for the default distances.
    nonisolated public func lightFade(of worldspace: Worldspace?) -> SIMD2<Float>? {
        guard
            let id = worldspace?.details.interiorLighting,
            let values = lightingTemplateIndexBuildingIfNeeded()[id.rawValue]?.values,
            let begin = values.lightFadeBegin, let end = values.lightFadeEnd
        else { return nil }
        return SIMD2(begin, end)
    }

    /// The interior's rooms and portals, each room lit by its `LNAM` template alone.
    nonisolated public func rooms(references: [PlacedReference]) -> RoomPortalGraph? {
        let templates = lightingTemplateIndexBuildingIfNeeded()
        return RoomPortalGraphBuilder.graph(references: references) { template in
            Self.renderLighting(cell: nil, template: templates[template.rawValue]?.values)
        }
    }

    /// A cell's light over its template, as the renderer takes it.
    nonisolated public static func renderLighting(
        cell: CellLightingValues?,
        template: CellLightingValues?
    ) -> RenderLighting? {
        guard let values = resolvedLighting(cell: cell, template: template) else { return nil }
        let ambient = values.directionalAmbient ?? .black
        let azimuth = MatrixMath.radians(fromDegrees: Float(values.directionalRotationXY))
        let elevation = MatrixMath.radians(fromDegrees: Float(values.directionalRotationZ))
        let direction = simd_normalize(SIMD3<Float>(
            cosf(elevation) * cosf(azimuth),
            cosf(elevation) * sinf(azimuth),
            sinf(elevation)
        ))
        let distances = FogParameters.cellDistances(near: values.fogNear, far: values.fogFar)
        let fog = FogParameters(
            nearColor: values.fogNearColor,
            farColor: values.fogFarColor ?? values.fogNearColor,
            nearDistance: distances.near,
            farDistance: distances.far,
            power: max(0.01, values.fogPower),
            maximum: min(max(values.fogMax ?? 1, 0), 1)
        )
        var lighting = RenderLighting(
            ambientColor: values.ambientColor,
            directionalAmbient: ambient,
            directionalDirection: direction,
            directionalColor: values.directionalColor * max(0, values.directionalFade),
            fog: fog
        )
        if let begin = values.lightFadeBegin, let end = values.lightFadeEnd {
            lighting.lightFade = SIMD2(begin, end)
        }
        return lighting
    }

    /// Per-field source selection. An inherited field prefers LGTM; a
    /// cell-local field prefers XCLL. Missing optional tails fall back to
    /// whichever source exists instead of manufacturing values.
    nonisolated public static func resolvedLighting(
        cell: CellLightingValues?,
        template: CellLightingValues?
    ) -> CellLightingValues? {
        guard let cell else { return template }
        guard let template else { return cell }
        let flags = cell.inherits
        func choose<T>(_ flag: CellLightingValues.InheritFlags, _ local: T, _ base: T) -> T {
            flags.contains(flag) ? base : local
        }
        func chooseOptional<T>(
            _ flag: CellLightingValues.InheritFlags,
            _ local: T?,
            _ base: T?
        ) -> T? {
            flags.contains(flag) ? (base ?? local) : (local ?? base)
        }
        return CellLightingValues(
            ambientColor: choose(.ambientColor, cell.ambientColor, template.ambientColor),
            directionalColor: choose(
                .directionalColor, cell.directionalColor, template.directionalColor
            ),
            fogNearColor: choose(.fogColor, cell.fogNearColor, template.fogNearColor),
            fogNear: choose(.fogNear, cell.fogNear, template.fogNear),
            fogFar: choose(.fogFar, cell.fogFar, template.fogFar),
            directionalRotationXY: choose(
                .directionalRotation,
                cell.directionalRotationXY,
                template.directionalRotationXY
            ),
            directionalRotationZ: choose(
                .directionalRotation,
                cell.directionalRotationZ,
                template.directionalRotationZ
            ),
            directionalFade: choose(
                .directionalFade, cell.directionalFade, template.directionalFade
            ),
            fogClipDistance: choose(
                .fogClipDistance, cell.fogClipDistance, template.fogClipDistance
            ),
            fogPower: choose(.fogPower, cell.fogPower, template.fogPower),
            directionalAmbient: chooseOptional(
                .ambientColor, cell.directionalAmbient, template.directionalAmbient
            ),
            fogFarColor: chooseOptional(.fogColor, cell.fogFarColor, template.fogFarColor),
            fogMax: chooseOptional(.fogMax, cell.fogMax, template.fogMax),
            lightFadeBegin: chooseOptional(
                .lightFadeDistances, cell.lightFadeBegin, template.lightFadeBegin
            ),
            lightFadeEnd: chooseOptional(
                .lightFadeDistances, cell.lightFadeEnd, template.lightFadeEnd
            ),
            inherits: []
        )
    }

    nonisolated public func resolvePointLights(
        _ references: [PlacedReference]
    ) -> [RenderPointLight] {
        let lights = lightIndexBuildingIfNeeded()
        return references.compactMap { reference -> RenderPointLight? in
            let base = lights[reference.base.rawValue]
            let emitted = reference.emittance.flatMap { lights[$0.rawValue] }
            guard let light = emitted ?? base, light.shinesWhenPlaced else { return nil }
            // `XRDS` adds to the record's radius (docs/skyrim/formats/lighting.md).
            let radius = Float(light.radius) + (reference.lightRadius ?? 0)
            guard radius.isFinite else { return nil }
            let placed = reference.details.lightData
            guard Self.fade(of: light, offset: placed?.fadeOffset) >= Self.dimmestLight else {
                return nil
            }
            var point = RenderPointLight(
                position: reference.placement.position,
                radius: radius > 0 ? radius : Self.smallestRadius,
                color: light.addedColor * Self.fade(of: light, offset: placed?.fadeOffset),
                falloffExponent: max(0.01, light.falloffExponent),
                animation: RenderLightAnimation(light: light, reference: reference.formID.rawValue),
                castsShadows: light.castsShadows,
                shadowDepthBias: Self.shadowDepthBias(placed?.shadowDepthBias)
            )
            point.shadowShape = Self.shadowShape(
                of: light, fieldOfViewOffset: placed?.fieldOfViewOffset,
                rotation: reference.placement.rotation
            )
            point.portalStrict = light.flags.contains(.portalStrict)
            point.animation?.placement = MatrixMath.placement(
                position: .zero, rotation: reference.placement.rotation, scale: reference.scale
            )
            point.lightsLandscape = !reference.lightSkipsLandscape
            point.neverFades = reference.isFullLOD
            if emitted == nil, let region = reference.emittance, !region.isNull {
                point.emittanceRegion = region.rawValue
            }
            return point
        }
    }

    /// The shadow view a light casts with, facing the reference's local +X axis.
    nonisolated static func shadowShape(
        of light: LightRecord, fieldOfViewOffset: Float?, rotation: SIMD3<Float>
    ) -> PointShadowShape {
        let kind: PointShadowKind? = if light.flags.contains(.shadowSpotlight) {
            .spot
        } else if light.flags.contains(.shadowHemisphere) {
            .hemisphere
        } else if light.flags.contains(.shadowOmnidirectional) {
            .omni
        } else {
            nil
        }
        let axes = PointShadowAxes(rotation: rotation)
        guard let kind else { return .omni(axes) }
        let offset = fieldOfViewOffset.flatMap { $0.isFinite ? $0 : nil } ?? 0
        return PointShadowShape(
            kind: kind, fieldOfView: light.fieldOfView.isFinite ? light.fieldOfView : 0,
            fieldOfViewOffset: offset, nearClip: light.nearClip,
            falloffExponent: light.falloffExponent.isFinite ? light.falloffExponent : 1,
            axes: axes
        )
    }

    /// The game skips a light whose dimmer is below this.
    nonisolated static let dimmestLight: Float = 0.05
    /// The radius of a light whose own is 0 or less.
    nonisolated static let smallestRadius: Float = 0.1

    /// The base fade plus the reference's `XLIG` offset. The flicker swing is a share of the
    /// colour, so it grows with the fade as the game's does.
    nonisolated static func fade(of light: LightRecord, offset: Float?) -> Float {
        let fade = light.fade + (offset.flatMap { $0.isFinite ? $0 : nil } ?? 0)
        return max(0, fade)
    }

    /// The `XLIG` shadow depth bias, 1 when absent or not a usable value.
    nonisolated static func shadowDepthBias(_ bias: Float?) -> Float {
        guard let bias, bias.isFinite, bias > 0 else { return 1 }
        return bias
    }

    nonisolated public func lightingTemplateIndexBuildingIfNeeded() -> [UInt32: LightingTemplate] {
        if let lightingTemplateIndex = owner.caches.lightingTemplateIndex {
            return lightingTemplateIndex
        }
        let index = owner.recordIndex.loadOrderRecords(of: "LGTM") { record, _ in
            try LightingTemplate(record: record)
        }
        owner.caches.lightingTemplateIndex = index
        return index
    }

    /// The `XEMI` light's colour, faded as a point light is. Any other form is taken
    /// as a region, whose weather gives the colour at the current hour.
    nonisolated func emittanceSource(of reference: PlacedReference) -> EmittanceSource? {
        guard let id = reference.emittance, !id.isNull else { return nil }
        guard let light = lightIndexBuildingIfNeeded()[id.rawValue] else {
            return .region(id.rawValue)
        }
        return .light(light.color * max(0, light.fade))
    }

    /// A weather's `TNAM` static: its references take the sky statics colour and fade
    /// (docs/skyrim/sky/weather-events.md#sky-statics).
    nonisolated func isSkyStatic(_ base: FormID) -> Bool {
        skyStaticBasesBuildingIfNeeded().contains(base.rawValue)
    }

    nonisolated func skyStatics(in references: RuntimeReferenceIndex) -> [UInt32: FormID] {
        let bases = skyStaticBasesBuildingIfNeeded()
        guard !bases.isEmpty else { return [:] }
        var found: [UInt32: FormID] = [:]
        for entry in references.sortedEntries() {
            guard let base = entry.placedReference?.base, bases.contains(base.rawValue) else {
                continue
            }
            found[entry.formID.rawValue] = base
        }
        return found
    }

    nonisolated private func skyStaticBasesBuildingIfNeeded() -> Set<UInt32> {
        if let bases = owner.caches.skyStaticBases {
            return bases
        }
        let weathers = owner.recordIndex
            .loadOrderRecords(of: "WTHR") { record, _ in try Weather(record: record) }
        let bases = Set(weathers.values.flatMap { $0.sky.skyStatics.map(\.rawValue) })
        owner.caches.skyStaticBases = bases
        return bases
    }

    nonisolated public func lightIndexBuildingIfNeeded() -> [UInt32: LightRecord] {
        if let lightIndex = owner.caches.lightIndex {
            return lightIndex
        }
        let index = owner.recordIndex
            .loadOrderRecords(of: "LIGH") { record, _ in try LightRecord(record: record) }
        owner.caches.lightIndex = index
        return index
    }
}
