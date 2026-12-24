// Every `NiControllerSequence` of a NIF with its keys, for meshes the engine plays
// by sequence name, such as the perk sky's stars and lines.
// Layout: docs/skyrim/formats/nif-sequences.md.

import Foundation
import OpenSkyFormatsCore
public import simd

/// One named animation of a mesh: its timing, its text keys, and its tracks.
nonisolated public struct NIFSequence: Equatable, Sendable {
    public let name: String
    public let timing: ControllerTiming
    /// `NiTextKeyExtraData`: names at sequence times, such as `start` and `end`.
    public let textKeys: [NIFKey<String>]
    public let tracks: [NIFSequenceTrack]

    public init(
        name: String, timing: ControllerTiming, textKeys: [NIFKey<String>],
        tracks: [NIFSequenceTrack]
    ) {
        self.name = name
        self.timing = timing
        self.textKeys = textKeys
        self.tracks = tracks
    }

    /// Seconds from start to stop at the sequence's frequency.
    public var duration: Float {
        (timing.stopTime - timing.startTime) / max(timing.frequency, .ulpOfOne)
    }

    /// The text keys whose time the sequence passes from `start` to `end` seconds after it
    /// started, in time order. The first step, from 0, includes a key at the start time.
    public func textKeys(passedFrom start: Float, to end: Float) -> [String] {
        guard end > start else { return [] }
        let from = keyTime(after: start)
        let to = keyTime(after: end)
        let span = timing.stopTime - timing.startTime
        let wrapped = timing.cycle != .clamp && span > 0
            && (end - start) * timing.frequency >= span
        return textKeys.filter { key in
            let afterStart = start <= 0 ? key.time >= from : key.time > from
            if wrapped || to < from {
                return afterStart || key.time <= to
            }
            return afterStart && key.time <= to
        }.map(\.value)
    }

    /// The key time `seconds` after the sequence started: a loop wraps, a clamp
    /// holds its last key.
    public func keyTime(after seconds: Float) -> Float {
        let span = timing.stopTime - timing.startTime
        let advanced = max(seconds, 0) * timing.frequency
        guard span > 0 else { return timing.startTime }
        switch timing.cycle {
        case .loop: return timing.startTime + advanced.truncatingRemainder(dividingBy: span)
        case .reverse:
            let phase = advanced.truncatingRemainder(dividingBy: 2 * span)
            return timing.startTime + (phase <= span ? phase : 2 * span - phase)
        case .clamp: return timing.startTime + min(advanced, span)
        }
    }
}

/// One controlled value of a sequence.
nonisolated public struct NIFSequenceTrack: Equatable, Sendable {
    public enum Target: Equatable, Sendable {
        /// A scene graph object by name.
        case node(String)
        /// A shader property by block index; it colours every shape that uses it.
        case shaderProperty(block: Int)
    }

    public enum Channel: Equatable, Sendable {
        case transform(NIFTransformChannel)
        /// nif.xml `EffectShaderControlledVariable` or `LightingShaderControlledFloat`.
        case shaderFloat(variable: UInt32, keys: [NIFKey<Float>])
        /// nif.xml `EffectShaderControlledColor` or `LightingShaderControlledColor`.
        case shaderColor(variable: UInt32, keys: [NIFKey<SIMD3<Float>>])
        case visibility([NIFKey<Bool>])
        /// `BSNiAlphaPropertyTestRefController`: the alpha test threshold, 0 to 255.
        case alphaTestReference([NIFKey<Float>])
        /// `NiFloatExtraDataController`: the value of the `NiFloatExtraData` named.
        case extraDataFloat(name: String, keys: [NIFKey<Float>])
    }

    public let target: Target
    public let channel: Channel

    public init(target: Target, channel: Channel) {
        self.target = target
        self.channel = channel
    }
}

/// An `NiTransformInterpolator`: a pose, where each part may be unset, and keys.
nonisolated public struct NIFTransformChannel: Equatable, Sendable {
    public let translation: SIMD3<Float>?
    public let rotation: simd_quatf?
    public let scale: Float?
    public let keys: NIFTransformData?

    public init(
        translation: SIMD3<Float>?, rotation: simd_quatf?, scale: Float?,
        keys: NIFTransformData?
    ) {
        self.translation = translation
        self.rotation = rotation
        self.scale = scale
        self.keys = keys
    }

    public func translation(at time: Float) -> SIMD3<Float>? {
        NIFKeySampler.vector(keys?.translations ?? [], at: time) ?? translation
    }

    public func rotation(at time: Float) -> simd_quatf? {
        keys?.rotation(at: time) ?? rotation
    }

    public func scale(at time: Float) -> Float? {
        NIFKeySampler.float(keys?.scales ?? [], at: time) ?? scale
    }
}

nonisolated extension NIFFile {
    /// Every controller sequence in the file, in block order.
    public func sequences() throws -> [NIFSequence] {
        try blocks.indices
            .filter { blocks[$0].typeName == NIFFile.ControllerSequenceDecoder.sequenceType }
            .map { try NIFFile.SequenceDecoder(file: self).sequence(blocks[$0]) }
    }

    /// The sequences of the controller manager on the root node, in the manager's order.
    public func rootSequences() throws -> [NIFSequence] {
        guard let root = roots.first.flatMap({ block(at: $0) }) else { return [] }
        var reader = BinaryReader(root.data)
        var next = try NIFObjectNET(reader: &reader, header: header).controllerRef
        var visited: Set<Int32> = []
        while let controller = block(at: next), visited.insert(next).inserted {
            var reader = BinaryReader(controller.data)
            guard controller.typeName == NIFControllerManager.typeName else {
                next = try NIFTimeController(reader: &reader).nextControllerRef
                continue
            }
            return try NIFControllerManager(reader: &reader).sequenceRefs
                .compactMap { block(at: $0) }
                .filter { $0.typeName == NIFFile.ControllerSequenceDecoder.sequenceType }
                .map { try NIFFile.SequenceDecoder(file: self).sequence($0) }
        }
        return []
    }

    private func block(at ref: Int32) -> NIFBlock? {
        blocks.indices.contains(Int(ref)) ? blocks[Int(ref)] : nil
    }
}
