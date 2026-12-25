// The animated node a placed light hangs on
// (docs/skyrim/formats/lighting.md#placed-lights-refr).

public import simd
import Synchronization

/// Carries the live place of a light's node from the animation of its model to the renderer.
nonisolated public final class LightMount: Sendable {
    private let state = Mutex<float4x4?>(nil)

    public init() {}

    /// The node in the world, nil until the animation has played once.
    public var node: float4x4? {
        state.withLock { $0 }
    }

    public func publish(_ node: float4x4) {
        state.withLock { $0 = node }
    }
}

nonisolated extension LightMount: Equatable {
    public static func == (lhs: LightMount, rhs: LightMount) -> Bool {
        lhs === rhs
    }
}

nonisolated extension RenderPointLight {
    /// The light where its node is now; a light without a moving node as it is.
    public var onNode: RenderPointLight {
        guard let node = mount?.node else { return self }
        var light = self
        light.position = SIMD3(node.columns.3.x, node.columns.3.y, node.columns.3.z)
        light.shadowShape = shadowShape.facing(PointShadowAxes(transform: node))
        light.animation?.placement = node
        return light
    }
}

nonisolated extension PointShadowShape {
    /// The same view turned to `axes`.
    func facing(_ axes: PointShadowAxes) -> PointShadowShape {
        switch self {
        case .omni: .omni(axes)
        case .hemisphere: .hemisphere(axes)
        case let .spot(spot): .spot(PointShadowSpot(
                forward: axes.forward, halfAngle: spot.halfAngle, nearClip: spot.nearClip,
                edgeExponent: spot.edgeExponent
            ))
        }
    }
}
