// A mesh's multi-bound in cache bytes: a flag, then the node, the centre, and the half size.

import OpenSkyFormatsCore
import simd

nonisolated extension ModelCacheCodec {
    static func encode(_ multiBound: MeshMultiBound?, into out: inout CachePayloadWriter) {
        out.bool(multiBound != nil)
        guard let multiBound else { return }
        out.value(multiBound.node)
        out.value(multiBound.center)
        out.value(multiBound.halfSize)
    }

    static func multiBound(_ input: inout CachePayloadReader) throws -> MeshMultiBound? {
        guard try input.bool() else { return nil }
        return try MeshMultiBound(
            node: input.value(float4x4.self), center: input.value(SIMD3<Float>.self),
            halfSize: input.value(SIMD3<Float>.self)
        )
    }
}
