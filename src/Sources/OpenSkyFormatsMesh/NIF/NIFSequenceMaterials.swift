// The shader tracks of a mesh's sequences, as material tracks.
// Layout: docs/skyrim/formats/nif-sequences.md.

import Foundation
import OpenSkyFormatsCore

nonisolated extension NIFFile {
    /// One shader value a sequence keys, with the shader property block it belongs to.
    struct SequenceShaderTrack {
        let sequence: String
        let block: Int
        let track: MaterialAnimation.Track
    }

    func sequenceShaderTracks() throws -> [SequenceShaderTrack] {
        let sequences = try sequences()
        guard sequences.contains(where: { $0.tracks.contains(where: \.isShader) })
        else { return [] }
        return sequences.flatMap { sequence in
            sequence.tracks.filter(\.isShader).flatMap { track in
                shaderBlocks(of: track.target).compactMap { block in
                    materialTrack(track, clock: sequence.materialClock, shader: block).map {
                        SequenceShaderTrack(sequence: sequence.name, block: block, track: $0)
                    }
                }
            }
        }
    }

    /// A track without a controller block names the shape or particle system instead.
    private func shaderBlocks(of target: NIFSequenceTrack.Target) -> [Int] {
        switch target {
        case let .shaderProperty(block): [block]
        case let .node(name): blocks.compactMap { shaderBlock(of: $0, named: name) }
        }
    }

    private func shaderBlock(of block: NIFBlock, named name: String) -> Int? {
        var found: (object: NIFObjectPrefix, shader: Int32)?
        if let shape = attempt({ try triShape(of: block) }) {
            found = (shape.object, shape.shaderPropertyRef)
        } else if block.typeName.hasSuffix("ParticleSystem") {
            found = attempt { try NIFParticleSystem(data: block.data, header: header) }
                .map { ($0.object, $0.shaderPropertyRef) }
        }
        guard let found, found.object.isNamed(name), found.shader >= 0 else { return nil }
        return Int(found.shader)
    }

    private func materialTrack(
        _ track: NIFSequenceTrack, clock: ControllerClock, shader index: Int
    ) -> MaterialAnimation.Track? {
        guard blocks.indices.contains(index) else { return nil }
        let shader = blocks[index]
        let isEffect = shader.typeName == Self.effectShaderType
        guard isEffect || NIFShaderAnimation.isShaderProperty(shader.typeName) else { return nil }
        var reader = BinaryReader(shader.data)
        // A lighting shader has its type before the NiObjectNET part.
        let shaderType = isEffect ? nil : attempt { try reader.readUInt32() }
        let target: MaterialAnimation.Target?
        let keys: [NIFKey<SIMD3<Float>>]
        switch track.channel {
        case let .shaderFloat(variable, floats):
            target = NIFShaderVariable.target(
                isEffect ? .effectFloat : .lightingFloat, variable, shaderType: shaderType
            )
            keys = floats.map(\.inFirstPart)
        case let .shaderColor(variable, colours):
            target = NIFShaderVariable.target(
                isEffect ? .effectColor : .lightingColor, variable, shaderType: shaderType
            )
            keys = colours
        default:
            return nil
        }
        let straight = NIFKeySampler.straightened(keys)
        guard let target, !straight.isEmpty else { return nil }
        return MaterialAnimation.Track(
            target: target, clock: clock, times: straight.map(\.time),
            values: straight.map(\.value)
        )
    }
}

nonisolated extension NIFSequenceTrack {
    fileprivate var isShader: Bool {
        switch channel {
        case .shaderFloat, .shaderColor: true
        default: false
        }
    }
}

nonisolated extension NIFObjectPrefix {
    fileprivate func isNamed(_ other: String) -> Bool {
        name?.caseInsensitiveCompare(other) == .orderedSame
    }
}

nonisolated extension NIFSequence {
    /// Seconds since the start as a key time, as `keyTime(after:)` maps them.
    fileprivate var materialClock: ControllerClock {
        let isStill = timing.stopTime <= timing.startTime
        return ControllerClock(
            cycle: timing.clock.cycle, frequency: isStill ? 0 : timing.frequency,
            phase: timing.startTime, startTime: timing.startTime, stopTime: timing.stopTime
        )
    }
}
