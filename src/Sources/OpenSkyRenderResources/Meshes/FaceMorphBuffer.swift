// FaceGen expression composition and its frame-safe GPU upload. TRI deltas
// are composed on the CPU because the named target set is sparse; the vertex
// shader reads one position and normal delta pair per face vertex before
// skinning.

import Foundation
@preconcurrency @unsafe public import Metal
public import OpenSkyFormatsMesh
import simd
import Synchronization

nonisolated public enum FaceMorphError: Error, Equatable {
    case vertexCountMismatch(tri: Int, mesh: Int)
    case bufferAllocationFailed
}

nonisolated public struct FaceMorphTarget: Sendable {
    public let name: String
    public let deltas: [MorphVertexDelta]
}

nonisolated public enum FaceMorphComposer: Sendable {
    public static func targets(from tri: TRIFile) -> [FaceMorphTarget] {
        let baseNormals = normals(vertices: tri.baseVertices, triangles: tri.triangles)
        return tri.morphTargets.map { target in
            let positions = zip(tri.baseVertices, target.scaledDeltas).map(+)
            let morphedNormals = normals(vertices: positions, triangles: tri.triangles)
            return FaceMorphTarget(
                name: target.name,
                deltas: zip(target.scaledDeltas, zip(morphedNormals, baseNormals)).map {
                    MorphVertexDelta(position: $0.0, normal: $0.1.0 - $0.1.1)
                }
            )
        }
    }

    public static func compose(
        targets: [FaceMorphTarget],
        weights: [String: Float],
        vertexCount: Int
    ) -> [MorphVertexDelta] {
        var positions = [SIMD3<Float>](repeating: .zero, count: vertexCount)
        var normals = [SIMD3<Float>](repeating: .zero, count: vertexCount)
        for target in targets {
            let weight = min(max(weights[target.name] ?? 0, 0), 1)
            guard weight > 0, target.deltas.count == vertexCount else { continue }
            for index in 0 ..< vertexCount {
                positions[index] += target.deltas[index].position * weight
                normals[index] += target.deltas[index].normal * weight
            }
        }
        return zip(positions, normals).map(MorphVertexDelta.init)
    }

    private static func normals(
        vertices: [SIMD3<Float>],
        triangles: [TRITriangle]
    ) -> [SIMD3<Float>] {
        var sums = [SIMD3<Float>](repeating: .zero, count: vertices.count)
        for triangle in triangles {
            let a = Int(triangle.vertices.x)
            let b = Int(triangle.vertices.y)
            let third = Int(triangle.vertices.z)
            let normal = simd_cross(vertices[b] - vertices[a], vertices[third] - vertices[a])
            sums[a] += normal
            sums[b] += normal
            sums[third] += normal
        }
        return sums.map { simd_length_squared($0) > 0 ? simd_normalize($0) : .zero }
    }
}

nonisolated public final class FaceMorphBuffer: Sendable {
    public let buffer: any MTLBuffer
    public let vertexCount: Int
    public let targets: [FaceMorphTarget]
    /// Weights that never change, such as the chargen sliders, added under every update.
    public let fixedWeights: [String: Float]
    /// Written on the main actor after the build queue hands the buffer over.
    private let deltas: Mutex<[MorphVertexDelta]>

    public convenience init(device: any MTLDevice, tri: TRIFile, mesh: RenderMesh) throws {
        try self.init(device: device, tris: [tri], mesh: mesh)
    }

    /// One buffer for several TRI files of the same mesh, such as a head part's race,
    /// chargen, and expression morphs.
    public init(
        device: any MTLDevice, tris: [TRIFile], mesh: RenderMesh,
        fixedWeights: [String: Float] = [:]
    ) throws {
        if let wrong = tris.first(where: { $0.baseVertices.count != mesh.vertexCount }) {
            throw FaceMorphError.vertexCountMismatch(
                tri: wrong.baseVertices.count, mesh: mesh.vertexCount
            )
        }
        vertexCount = mesh.vertexCount
        let targets = tris.flatMap(FaceMorphComposer.targets(from:))
        self.targets = targets
        self.fixedWeights = fixedWeights
        deltas = Mutex(FaceMorphComposer.compose(
            targets: targets, weights: fixedWeights, vertexCount: mesh.vertexCount
        ))
        let length = vertexCount * MorphVertexLayout.stride * GPUFactory.maxFramesInFlight
        guard let buffer = device.makeBuffer(length: length, options: .storageModeShared) else {
            throw FaceMorphError.bufferAllocationFailed
        }
        self.buffer = buffer
        buffer.label = "\(mesh.name ?? "face").morph-deltas"
        for slot in 0 ..< GPUFactory.maxFramesInFlight {
            prepare(slot: slot)
        }
    }

    /// A stream with no TRI targets, whose position deltas a simulation writes, such as
    /// the cape cloth (docs/skyrim/actors/cape-cloth.md).
    public init(device: any MTLDevice, simulating mesh: RenderMesh) throws {
        vertexCount = mesh.vertexCount
        targets = []
        fixedWeights = [:]
        deltas = Mutex(Array(
            repeating: MorphVertexDelta(position: .zero, normal: .zero), count: mesh.vertexCount
        ))
        let length = vertexCount * MorphVertexLayout.stride * GPUFactory.maxFramesInFlight
        guard let buffer = device.makeBuffer(length: length, options: .storageModeShared) else {
            throw FaceMorphError.bufferAllocationFailed
        }
        self.buffer = buffer
        buffer.label = "\(mesh.name ?? "cloth").cloth-deltas"
        for slot in 0 ..< GPUFactory.maxFramesInFlight {
            prepare(slot: slot)
        }
    }

    /// Sets each vertex's position delta; the normals stay. A wrong count is ignored.
    public func setPositionDeltas(_ positions: [SIMD3<Float>]) {
        guard positions.count == vertexCount else { return }
        let next = positions.map { MorphVertexDelta(position: $0, normal: .zero) }
        deltas.withLock { $0 = next }
    }

    public func update(weights: [String: Float]) {
        let composed = FaceMorphComposer.compose(
            targets: targets, weights: weights.merging(fixedWeights) { $1 },
            vertexCount: vertexCount
        )
        deltas.withLock { $0 = composed }
    }

    public func prepare(slot: Int) {
        let destination = unsafe buffer.contents().advanced(by: byteOffset(slot: slot))
        deltas.withLock {
            unsafe destination.copyMemory(
                from: $0,
                byteCount: vertexCount * MorphVertexLayout.stride
            )
        }
    }

    public func byteOffset(slot: Int) -> Int {
        slot * vertexCount * MorphVertexLayout.stride
    }
}
