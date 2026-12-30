// `TranslateTo`, `SplineTranslateTo`, `SplineTranslateToRefNode`, and `StopTranslation`. Angles
// are degrees and the rotation cap degrees per second. See
// docs/skyrim/scripting/papyrus-translation.md.

import Foundation
import OpenSkyFormatsCore
import OpenSkyFormatsESM
import OpenSkyScriptingInterface
import OpenSkyWorldState
import simd

extension PapyrusNativeFunctions.TranslationNatives {
    public static func installTranslation(into registry: inout PapyrusNativeRegistry) {
        scriptState("ObjectReference", "TranslateTo", into: &registry) { call, bridge, key in
            start(call, bridge, key, request(call, isSpline: false))
        }
        scriptState("ObjectReference", "SplineTranslateTo", into: &registry) { call, bridge, key in
            start(call, bridge, key, request(call, isSpline: true))
        }
        installNodeMove(into: &registry)
        scriptState("ObjectReference", "StopTranslation", into: &registry) { call, bridge, key in
            bridge.scriptedMoves.stopTranslation(of: key)
                ? .returned(.none)
                : failure(call, "Failed to stop moving reference because it has no parent cell")
        }
    }

    /// `SplineTranslateToRefNode(ObjectReference arTarget, string arNodeName, float
    /// afTangentMagnitude, float afSpeed, float afMaxRotationSpeed = 0.0)`. The node is read
    /// once; a model still loading starts the move when it has loaded.
    private static func installNodeMove(into registry: inout PapyrusNativeRegistry) {
        scriptState(
            "ObjectReference", "SplineTranslateToRefNode", into: &registry
        ) { call, bridge, key in
            guard
                let target = objectArgument(call, at: 0).flatMap(bridge.referenceKey(for:)),
                let name = string(call, at: 1), let lookup = bridge.gameNatives.nodeTransform
            else { return start(call, bridge, key, nil) }
            let later = { [weak bridge] (node: simd_float4x4?) -> PapyrusValue in
                if let bridge {
                    _ = start(call, bridge, key, node.flatMap { request(call, to: $0) })
                }
                return .none
            }
            switch lookup(target, name, later) {
            case let .found(node): return start(call, bridge, key, request(call, to: node))
            case .missing: return start(call, bridge, key, nil)
            case let .loading(token): return .suspended(.external(token))
            }
        }
    }

    private static func start(
        _ call: PapyrusNativeCall, _ bridge: PapyrusWorldStateBridge, _ key: ReferenceKey,
        _ request: ScriptedMoveRequest?
    ) -> PapyrusNativeResult {
        do throws(ScriptedMoveRefusal) {
            try bridge.scriptedMoves.startTranslation(of: key, request)
            return .returned(.none)
        } catch {
            return failure(call, error.rawValue)
        }
    }

    /// A spline move puts its tangent before the speed.
    private static func request(
        _ call: PapyrusNativeCall, isSpline: Bool
    ) -> ScriptedMoveRequest? {
        let numbers = (0 ..< 6).compactMap { float(call, at: $0) }
        guard numbers.count == 6 else { return nil }
        let place = PlacedAngles(
            position: SIMD3(numbers[0], numbers[1], numbers[2]),
            rotation: SIMD3(numbers[3], numbers[4], numbers[5]) * .pi / 180
        )
        return request(
            call, to: place, tangentIndex: isSpline ? 6 : nil, speedIndex: isSpline ? 7 : 6
        )
    }

    private static func request(
        _ call: PapyrusNativeCall, to node: simd_float4x4
    ) -> ScriptedMoveRequest? {
        let origin = node.columns.3
        let place = PlacedAngles(
            position: SIMD3(origin.x, origin.y, origin.z),
            rotation: MatrixMath.eulerAngles(of: MatrixMath.orientation(of: node))
        )
        return request(call, to: place, tangentIndex: 2, speedIndex: 3)
    }

    private static func request(
        _ call: PapyrusNativeCall, to place: PlacedAngles, tangentIndex: Int?, speedIndex: Int
    ) -> ScriptedMoveRequest? {
        guard let speed = float(call, at: speedIndex) else { return nil }
        var request = ScriptedMoveRequest(
            position: place.position, rotation: place.rotation, speed: speed
        )
        if let tangentIndex {
            guard let tangent = float(call, at: tangentIndex) else { return nil }
            request.tangent = tangent
        }
        request.maxRotationSpeed = (float(call, at: speedIndex + 1) ?? 0) * .pi / 180
        return request
    }

    /// A place with its angles in radians.
    private struct PlacedAngles {
        let position: SIMD3<Float>
        let rotation: SIMD3<Float>
    }
}
