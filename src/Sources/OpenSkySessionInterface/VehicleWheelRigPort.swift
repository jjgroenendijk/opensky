public import OpenSkyFormatsAnimation
public import simd

/// What the world adapters use of `VehicleWheelRig`.
public protocol VehicleWheelRigPort {
    func pose(_ moves: [String: float4x4]) -> [HKABonePose]
}
