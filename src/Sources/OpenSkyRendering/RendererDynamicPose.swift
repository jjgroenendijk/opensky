// Drawing a reference physics is moving. The baked instance matrix stays, and the
// rigid delta from built to live pose is applied at instance upload, so no cell
// rebuilds and the draw group never changes. The skinned player body rebuilds its
// groups instead. See docs/opensky/physics/dynamic-body-drawing.md.

import OpenSkyFormatsCore
import simd

nonisolated extension DrawInstance {
    /// This instance carried through a rigid transform: matrices recomposed and
    /// the culling AABB moved with them, so a body that has left its baked
    /// bounds is still drawn.
    func moved(by delta: float4x4) -> DrawInstance {
        let matrix = delta * modelMatrix
        var moved = DrawInstance(
            modelMatrix: matrix,
            normalMatrix: MatrixMath.normalMatrix(matrix),
            bounds: bounds?.transformed(by: delta),
            castsShadows: castsShadows,
            receivesPointLights: receivesPointLights,
            receivesShadows: receivesShadows,
            referenceFormID: referenceFormID,
            layer: layer,
            owner: owner
        )
        moved.multiBound = multiBound?.transformed(by: delta)
        moved.baseFadeCategory = baseFadeCategory
        moved.fadesAsDecal = fadesAsDecal
        moved.fadeOut = fadeOut
        moved.alphaFade = alphaFade
        moved.isHeldWeapon = isHeldWeapon
        moved.isOffHandWeapon = isOffHandWeapon
        moved.skyStatic = skyStatic
        moved.fadeChangesPass = fadeChangesPass
        moved.shapeOrder = shapeOrder
        moved.castsFromLights = castsFromLights
        return moved
    }
}

extension Renderer {
    /// The instance as this frame draws it: baked, or moved when a body owns it. An
    /// identity check skips the map lookups, and a body at rest is absent from the map.
    /// A posed actor is culled by the sphere around its posed bones, so a body a seat idle
    /// moves far from its root still draws (docs/skyrim/rendering/actor-culling.md).
    func drawn(_ instance: DrawInstance) -> DrawInstance {
        guard instance.referenceFormID != 0 else { return instance }
        let delta = instanceDeltas.isEmpty ? nil : instanceDeltas[instance.referenceFormID]
        var drawn = delta.map { instance.moved(by: $0) } ?? instance
        if
            instance.layer == .actors, drawn.bounds != nil,
            let sphere = actorPoseBounds[instance.referenceFormID],
            let built = scene.referencePlacements[instance.referenceFormID]
        {
            let placement = delta.map { $0 * built } ?? built
            drawn.bounds = sphere.transformed(by: placement).box
        }
        return drawn
    }

    /// How far `instance` has faded out this frame: its reference fade or its own.
    func fadeOut(of instance: DrawInstance) -> Float {
        let fades = frameInput.instancePoses.fades
        let bodies = frameInput.instancePoses.bodyFades
        guard
            instance.referenceFormID != 0,
            !fades.isEmpty || !actorCameraFadeOuts.isEmpty || !bodies.isEmpty
        else { return min(max(instance.fadeOut, 0), 1) }
        let faded = max(
            fades[instance.referenceFormID] ?? 0,
            bodies[instance.referenceFormID] ?? 0,
            actorCameraFadeOuts[instance.referenceFormID] ?? 0,
            instance.fadeOut
        )
        return min(max(faded, 0), 1)
    }

    /// How much of a sky static its weathers take away: 0 whole, 1 hidden.
    func skyStaticFade(of instance: DrawInstance) -> Float {
        guard instance.skyStatic != 0 else { return 0 }
        return frameInput.instancePoses.skyStaticFades[instance.skyStatic] ?? 0
    }

    /// A vehicle follower wins over a walking pose, because a rider does not walk. A
    /// scripted move wins over both, because a script placed it on purpose.
    func mergeInstanceDeltas() {
        let input = frameInput.instancePoses
        var moving = input.npcDeltas.isEmpty
            ? input.dynamicDeltas
            : input.dynamicDeltas.merging(input.npcDeltas) { _, npc in npc }
        let sources: [(poses: [UInt32: float4x4], unscaled: Set<UInt32>)] = [
            (input.vehiclePoses, input.unscaledVehicleRiders), (input.scriptedPoses, []),
            (input.carriedArrowPoses, [])
        ]
        for (poses, unscaled) in sources where !poses.isEmpty {
            moving.merge(deltas(from: poses, unscaled: unscaled)) { _, posed in posed }
        }
        // A child follows its parent's node, and the parent's own move on top of it.
        for (child, move) in input.attachedMoves {
            moving[child] = (moving[move.parent] ?? matrix_identity_float4x4) * move.delta
        }
        instanceDeltas = moving
    }

    /// A rebuilt cell bakes a newer placement, so the delta follows the current scene.
    /// An `unscaled` reference draws at the pose's own scale of 1.
    private func deltas(
        from poses: [UInt32: float4x4], unscaled: Set<UInt32>
    ) -> [UInt32: float4x4] {
        poses.reduce(into: [:]) { deltas, entry in
            guard let built = scene.referencePlacements[entry.key] else { return }
            let base = unscaled.contains(entry.key) ? built : Self.rigid(built)
            deltas[entry.key] = entry.value * base.inverse
        }
    }

    /// The placement without its scale, so the delta keeps the built scale.
    private static func rigid(_ matrix: float4x4) -> float4x4 {
        func unit(_ column: SIMD4<Float>) -> SIMD4<Float> {
            SIMD4(simd_normalize(SIMD3(column.x, column.y, column.z)), 0)
        }
        return float4x4(
            unit(matrix.columns.0), unit(matrix.columns.1), unit(matrix.columns.2),
            matrix.columns.3
        )
    }
}
