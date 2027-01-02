// The drawn shafts of a cart, which point at the horse that pulls it
// (docs/skyrim/world/cart-tow-rig.md#the-harness-and-the-shafts).

public import OpenSkyFormatsMesh
import simd

nonisolated public struct CartShafts: Sendable {
    /// The node of the front bar that holds the shafts, lowercased.
    public static let nodeName = "fronthorsecarriage01"
    /// How far below the horse's bone the shafts point.
    private static let drop: Float = 20

    /// The places of the front bar and of the shafts in the model.
    let bar: float4x4
    let shafts: float4x4

    init(bar: float4x4, shafts: float4x4) {
        self.bar = bar
        self.shafts = shafts
    }

    /// The bones of a horse's harness that hang from the shafts, and their places there.
    public static let harness: [String: SIMD3<Float>] = [
        "HarnessLeftBone": SIMD3(-50, 163, 13), "HarnessRightBone": SIMD3(50, 163, 13)
    ]

    /// Nil for a model without the two nodes.
    public init?(file: NIFFile) throws {
        let hierarchy = try file.nodeHierarchy()
        func place(_ name: String) -> float4x4? {
            hierarchy.names.first { $0.value.lowercased() == name }
                .flatMap { hierarchy.worldTransforms[$0.key] }
        }
        guard
            let bar = place(CartRigDefinition.frontBarName),
            let shafts = place(Self.nodeName)
        else { return nil }
        self.init(bar: bar, shafts: shafts)
    }

    /// The move of the shafts from their place in the model. The front bar has moved by
    /// `barMove`, and the horse's bone is at `spine`.
    func move(barMove: float4x4, spine: float4x4) -> float4x4 {
        let barPlace = barMove * bar
        let node = (bar.inverse * shafts).columns.3
        let bone = (barPlace.inverse * spine).columns.3
        let reach = SIMD3(bone.x, bone.y, bone.z - Self.drop) - SIMD3(node.x, node.y, node.z)
        guard simd_length(reach) > 0.001 else { return barMove }
        var turned = float4x4(simd_quatf(from: SIMD3(0, 1, 0), to: simd_normalize(reach)))
        turned.columns.3 = node
        return barPlace * turned * shafts.inverse
    }
}
