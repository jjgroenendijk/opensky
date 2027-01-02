// The physics bodies and joints of a cart that a horse can tow: the carriage, the front bar
// that steers, and the wheels. See docs/skyrim/world/cart-tow-rig.md.

public import OpenSkyFormatsESM
public import OpenSkyFormatsMesh
import simd

nonisolated public struct CartRigDefinition: Sendable {
    /// The node of the beam that turns on the carriage and holds the front wheels and shafts.
    public static let frontBarName = "frontbar"
    public static let wheelPrefix = "wheel"

    /// The lowercased node name of each body.
    let names: [String]
    let bodies: [DynamicBodyDefinition]
    let joints: [RagdollJointDefinition]
    let carriage: Int
    let frontBar: Int
    /// The tip of the shafts, from the front bar's centre of mass.
    let shaftTip: SIMD3<Float>
    /// The drawn shafts, for a model that has them.
    public var shafts: CartShafts?

    /// The tip of the shafts from the turntable's pivot.
    private static let shaftReach = SIMD3<Float>(0, 210, 49)
    /// What the tether makes of the bodies. The inertia stays as the file gives it.
    private static let towedMass: Float = 130
    private static let wheelTuning = (
        friction: Float(100), linearDamping: Float(0.005), angularDamping: Float(0.01)
    )
    private static let frontBarDamping: Float = 0.01

    /// Nil for a model without a front bar on a limited hinge.
    public init?(model: NIFCollisionModel, materials: MaterialTypeIndex? = nil) {
        let names = model.bodies.compactMap(\.targetName)
        guard
            let parts = RagdollDefinition(
                model: model, boneNames: names,
                bindMatrices: names.map { _ in matrix_identity_float4x4 }, materials: materials
            )
        else { return nil }
        let keys = parts.bones.map { $0.boneName.lowercased() }
        guard
            let bar = keys.firstIndex(of: Self.frontBarName),
            let turntable = parts.joints.first(where: { joint in
                guard case .limitedHinge = joint.limits else { return false }
                return joint.bodyA == bar || joint.bodyB == bar
            })
        else { return nil }
        self.names = keys
        joints = parts.joints
        frontBar = bar
        carriage = turntable.bodyA == bar ? turntable.bodyB : turntable.bodyA
        let pivot = turntable.bodyA == bar ? turntable.frameA.pivot : turntable.frameB.pivot
        shaftTip = pivot + Self.shaftReach
        bodies = parts.bones.enumerated().map { index, bone in
            var body = bone.body
            body.mayRest = false
            if keys[index].hasPrefix(Self.wheelPrefix) {
                body.retune(
                    mass: Self.towedMass, friction: Self.wheelTuning.friction,
                    linearDamping: Self.wheelTuning.linearDamping,
                    angularDamping: Self.wheelTuning.angularDamping
                )
            } else if index == bar {
                body.retune(
                    mass: Self.towedMass, linearDamping: Self.frontBarDamping,
                    angularDamping: Self.frontBarDamping
                )
            } else {
                body.retune(mass: Self.towedMass)
            }
            return body
        }
    }

    func isWheel(_ index: Int) -> Bool {
        names[index].hasPrefix(Self.wheelPrefix)
    }
}
