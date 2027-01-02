// The drawn model of a placed reference, for the use key's exact test.
// Rule: docs/skyrim/world/activation-pick.md#the-test-against-the-drawn-model.

public import OpenSkyFormatsCore
public import OpenSkyPhysics
public import OpenSkyRendering
import OpenSkyRenderResources
public import simd

/// One model of a reference where the build placed it. A reference has more than one when
/// add-on models stand on its nodes.
nonisolated public struct DrawnReference: Sendable {
    public let model: RenderModel
    public let transform: float4x4

    public init(model: RenderModel, transform: float4x4) {
        self.model = model
        self.transform = transform
    }

    /// The meshes that `ray` may meet, after the reference moved by `move` from its build place.
    public func pickShapes(movedBy move: float4x4, along ray: RaySegment) -> [DrawnPickShape] {
        let place = move * transform
        return model.meshes.compactMap {
            $0.pickShape(
                placedBy: place, from: ray.origin, within: ray.maximumDistance,
                along: ray.direction
            )
        }
    }

    /// Every reference of `instances` with its models. One whose model draws nothing keeps an
    /// entry, because the exact test then finds nothing on it.
    static func index(_ instances: [ResolvedInstance]) -> [UInt32: [DrawnReference]] {
        instances.reduce(into: [:]) { models, instance in
            models[instance.formID, default: []].append(
                DrawnReference(model: instance.model, transform: instance.transform)
            )
        }
    }
}
