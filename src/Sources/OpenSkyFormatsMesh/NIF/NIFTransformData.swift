// `NiTransformData` keyframes: the rotation, translation, and scale keys of one
// animated transform. Layout: docs/skyrim/formats/nif.md#camera-animation.

import Foundation
import OpenSkyFormatsCore
public import simd

/// One interpolation key. TBC values are read past and not kept, so those keys sample
/// linearly.
nonisolated public struct NIFKey<Value: Equatable & Sendable>: Equatable, Sendable {
    public let time: Float
    public let value: Value
    /// Set for a quadratic key only.
    public let tangents: NIFKeyTangents<Value>?

    public init(time: Float, value: Value, tangents: NIFKeyTangents<Value>? = nil) {
        self.time = time
        self.value = value
        self.tangents = tangents
    }
}

/// The slopes of a quadratic key, each as a change over the whole span on its side.
nonisolated public struct NIFKeyTangents<Value: Equatable & Sendable>: Equatable, Sendable {
    /// Over the span that ends at the key; first in the file.
    public let arriving: Value
    /// Over the span that starts at the key.
    public let leaving: Value

    public init(arriving: Value, leaving: Value) {
        self.arriving = arriving
        self.leaving = leaving
    }
}

nonisolated enum NIFKeyType: UInt32, Equatable, Sendable {
    case linear = 1
    case quadratic = 2
    case tbc = 3
    case xyzRotation = 4
    case constant = 5
}

nonisolated public struct NIFTransformData: Equatable, Sendable {
    static let typeName = "NiTransformData"

    let rotationType: NIFKeyType?
    /// Quaternion keys, as `simd_quatf`. Empty for XYZ rotation data.
    public let rotations: [NIFKey<simd_quatf>]
    /// X, Y, and Z angle keys in radians, used when `rotationType` is `xyzRotation`.
    public let eulerRotations: [[NIFKey<Float>]]
    public let translations: [NIFKey<SIMD3<Float>>]
    public let scales: [NIFKey<Float>]

    init(data: Data) throws {
        var reader = BinaryReader(data)
        let rotationCount = try Int(reader.readUInt32())
        var rotationType: NIFKeyType?
        var rotations: [NIFKey<simd_quatf>] = []
        var euler: [[NIFKey<Float>]] = []
        if rotationCount > 0 {
            let type = try Self.keyType(reader.readUInt32())
            rotationType = type
            if type == .xyzRotation {
                euler = try (0 ..< 3)
                    .map { _ in try Self.keyGroup(&reader) { try $0.readFloat32() } }
            } else {
                try Self.checkCount(rotationCount, stride: 20, reader)
                for _ in 0 ..< rotationCount {
                    let time = try reader.readFloat32()
                    let quaternion = try Self.readQuaternion(&reader)
                    if type == .tbc {
                        reader.skip(12)
                    }
                    rotations.append(NIFKey(time: time, value: quaternion))
                }
            }
        }
        self.rotationType = rotationType
        self.rotations = rotations
        eulerRotations = euler
        translations = try Self.keyGroup(&reader) { try $0.readVector3() }
        scales = reader.bytesRemaining >= 4
            ? try Self.keyGroup(&reader) { try $0.readFloat32() } : []
    }

    /// nif.xml stores w first; `simd_quatf` takes the vector part first.
    static func readQuaternion(_ reader: inout BinaryReader) throws -> simd_quatf {
        let w = try reader.readFloat32()
        let vector = try reader.readVector3()
        return simd_quatf(ix: vector.x, iy: vector.y, iz: vector.z, r: w)
    }

    /// nif.xml `KeyGroup`: count, key type, then keys. `keySize` is the smallest key on
    /// disk, so a count the block cannot hold throws before allocating.
    static func keyGroup<Value>(
        _ reader: inout BinaryReader,
        keySize: Int = 8,
        value read: (inout BinaryReader) throws -> Value
    ) throws -> [NIFKey<Value>] {
        let count = try Int(reader.readUInt32())
        guard count > 0 else { return [] }
        let type = try keyType(reader.readUInt32())
        try checkCount(count, stride: keySize, reader)
        var keys: [NIFKey<Value>] = []
        keys.reserveCapacity(count)
        for _ in 0 ..< count {
            let time = try reader.readFloat32()
            let value = try read(&reader)
            var tangents: NIFKeyTangents<Value>?
            switch type {
            case .quadratic:
                let arriving = try read(&reader)
                tangents = try NIFKeyTangents(arriving: arriving, leaving: read(&reader))
            case .tbc:
                reader.skip(12)
            case .linear, .constant, .xyzRotation:
                break
            }
            keys.append(NIFKey(time: time, value: value, tangents: tangents))
        }
        return keys
    }

    private static func keyType(_ raw: UInt32) throws -> NIFKeyType {
        guard let type = NIFKeyType(rawValue: raw) else {
            throw NIFError.malformed("unknown key type \(raw)")
        }
        return type
    }

    /// Rejects a count the block cannot hold, before allocating for it.
    private static func checkCount(_ count: Int, stride: Int, _ reader: BinaryReader) throws {
        guard count * stride <= reader.bytesRemaining else {
            throw NIFError.malformed("key count \(count) exceeds block size")
        }
    }
}

nonisolated extension NIFTransformData {
    /// Slerp between quaternion keys, or X then Y then Z angles for XYZ data. Nil
    /// without rotation keys.
    public func rotation(at time: Float) -> simd_quatf? {
        if let rotation = NIFKeySampler.rotation(rotations, at: time) {
            return rotation
        }
        guard eulerRotations.count == 3, eulerRotations.contains(where: { !$0.isEmpty })
        else { return nil }
        let angles = eulerRotations.map { NIFKeySampler.float($0, at: time) ?? 0 }
        return simd_quatf(angle: angles[2], axis: [0, 0, 1])
            * simd_quatf(angle: angles[1], axis: [0, 1, 0])
            * simd_quatf(angle: angles[0], axis: [1, 0, 0])
    }
}
