// `BSPSysArrayEmitter`: a particle is born on the line from a source node to its parent.
// Rules: docs/skyrim/formats/art-objects.md#particle-arrays.

import Foundation
import OpenSkyFormatsCore
import simd

/// One birth line: a particle starts at `parent + t x (source - parent)`, `t` from 0 to 1.
nonisolated public struct ParticleArraySegment: Equatable, Sendable {
    public var parent: SIMD3<Float>
    public var source: SIMD3<Float>

    public init(parent: SIMD3<Float>, source: SIMD3<Float>) {
        self.parent = parent
        self.source = source
    }

    public func point(at along: Float) -> SIMD3<Float> {
        parent + along * (source - parent)
    }
}

/// The own sources of an array emitter: the children of its emitter object.
nonisolated public struct ParticleArraySource: Equatable, Sendable {
    let emitterObjectRef: Int32
    /// The emitter object's name, which a walk over a target model skips.
    public var emitterObjectName: String?
    /// In the particle system's own space.
    public var segments: [ParticleArraySegment]
    /// The art's attach techniques turn this emitter onto the nodes of its target.
    public var followsTarget = false

    public init(
        emitterObjectRef: Int32 = -1,
        emitterObjectName: String? = nil,
        segments: [ParticleArraySegment] = []
    ) {
        self.emitterObjectRef = emitterObjectRef
        self.emitterObjectName = emitterObjectName
        self.segments = segments
    }
}

nonisolated extension NIFFile {
    /// Fills an array emitter's own sources. `system` is the system's model transform;
    /// `placed` the parent transform of each block the walk reached.
    func withArraySources(
        _ emitter: ParticleEmitter, system: float4x4, placed: [Int: float4x4], followsTarget: Bool
    ) -> ParticleEmitter {
        guard case var .array(source) = emitter.shape else { return emitter }
        source.followsTarget = followsTarget
        let ref = Int(source.emitterObjectRef)
        guard ref >= 0, ref < blocks.count, let parent = placed[ref] else {
            return emitter.replacingShape(.array(source))
        }
        var reader = BinaryReader(blocks[ref].data)
        let local = attempt { try NIFObjectPrefix(reader: &reader, header: header) }?
            .localTransform ?? matrix_identity_float4x4
        let object = system.inverse * parent * local
        return emitter.replacingShape(.array(withArraySources(source, object: object)))
    }

    /// Fills an array emitter's own sources. `object` is the emitter object's transform in
    /// the system's space.
    func withArraySources(_ source: ParticleArraySource, object: float4x4) -> ParticleArraySource {
        let index = Int(source.emitterObjectRef)
        guard index >= 0, index < blocks.count else { return source }
        var filled = source
        var reader = BinaryReader(blocks[index].data)
        filled.emitterObjectName = attempt {
            try NIFObjectPrefix(reader: &reader, header: header).name
        }
        guard
            NIFNode.traversedTypes.contains(blocks[index].typeName),
            let node = attempt({ try NIFNode(data: blocks[index].data, header: header) })
        else { return filled }
        let parent = object.columns.3
        for ref in node.children where ref >= 0 && Int(ref) < blocks.count {
            var childReader = BinaryReader(blocks[Int(ref)].data)
            guard
                let child = attempt({
                    try NIFObjectPrefix(reader: &childReader, header: header)
                })
            else { continue }
            let position = object * child.localTransform.columns.3
            filled.segments.append(ParticleArraySegment(
                parent: SIMD3(parent.x, parent.y, parent.z),
                source: SIMD3(position.x, position.y, position.z)
            ))
        }
        return filled
    }
}
