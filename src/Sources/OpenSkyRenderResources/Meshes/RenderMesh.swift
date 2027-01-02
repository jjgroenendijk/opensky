// Engine Mesh -> GPU buffers for the static-mesh pipeline. The interleaved layout is
// defined once here, so Swift packing and the shader's `stage_in` cannot drift. Missing
// attributes get neutral defaults, because vanilla NIFs omit them legitimately.

import Foundation
@preconcurrency @unsafe public import Metal
import OpenSkyAssetCache
public import OpenSkyFormatsCore
import OpenSkyShaderTypes
public import simd
import Synchronization

nonisolated public enum RenderMeshError: Error, Equatable {
    /// Triangle index points past the vertex array (defensive: parsers
    /// validate, but this data ultimately comes from external files).
    case indexOutOfRange(index: UInt16, vertexCount: Int)
    case boneIndexOutOfRange(index: UInt16, boneCount: Int)
    case invalidSkinningData
    case emptyMesh
    case bufferAllocationFailed
}

/// Second stream for skinned meshes. Swift's SIMD alignment makes this 32
/// bytes (16-byte float4, 8-byte ushort4, tail padding); descriptor uses the
/// same MemoryLayout stride so CPU/GPU packing cannot drift.
nonisolated public struct SkinVertex: Sendable {
    let weights: SIMD4<Float>
    let boneIndices: SIMD4<UInt16>
}

nonisolated public enum SkinVertexLayout: Sendable {
    public static let weightsOffset = 0
    public static let boneIndicesOffset = 16
    public static let stride = MemoryLayout<SkinVertex>.stride

    public static func vertexDescriptor() -> MTLVertexDescriptor {
        let descriptor = StaticVertexLayout.vertexDescriptor()
        let buffer = BufferIndex.skinningAttributes.rawValue
        descriptor.attributes[VertexAttribute.boneWeights.rawValue].format = .float4
        descriptor.attributes[VertexAttribute.boneWeights.rawValue].offset = weightsOffset
        descriptor.attributes[VertexAttribute.boneWeights.rawValue].bufferIndex = buffer
        descriptor.attributes[VertexAttribute.boneIndices.rawValue].format = .ushort4
        descriptor.attributes[VertexAttribute.boneIndices.rawValue].offset = boneIndicesOffset
        descriptor.attributes[VertexAttribute.boneIndices.rawValue].bufferIndex = buffer
        descriptor.layouts[buffer].stride = stride
        descriptor.layouts[buffer].stepRate = 1
        descriptor.layouts[buffer].stepFunction = .perVertex
        return descriptor
    }
}

/// Actor-local FaceGen expression stream. SIMD3 occupies 16 bytes in Swift,
/// matching the explicitly separated float3 attributes Metal reads.
nonisolated public struct MorphVertexDelta: Sendable {
    public let position: SIMD3<Float>
    public let normal: SIMD3<Float>
}

nonisolated public enum MorphVertexLayout: Sendable {
    public static let positionOffset = 0
    public static let normalOffset = 16
    public static let stride = MemoryLayout<MorphVertexDelta>.stride

    public static func vertexDescriptor() -> MTLVertexDescriptor {
        let descriptor = SkinVertexLayout.vertexDescriptor()
        let buffer = BufferIndex.morphDeltas.rawValue
        descriptor.attributes[VertexAttribute.morphPositionDelta.rawValue].format = .float3
        descriptor.attributes[VertexAttribute.morphPositionDelta.rawValue].offset = positionOffset
        descriptor.attributes[VertexAttribute.morphPositionDelta.rawValue].bufferIndex = buffer
        descriptor.attributes[VertexAttribute.morphNormalDelta.rawValue].format = .float3
        descriptor.attributes[VertexAttribute.morphNormalDelta.rawValue].offset = normalOffset
        descriptor.attributes[VertexAttribute.morphNormalDelta.rawValue].bufferIndex = buffer
        descriptor.layouts[buffer].stride = stride
        descriptor.layouts[buffer].stepRate = 1
        descriptor.layouts[buffer].stepFunction = .perVertex
        return descriptor
    }
}

/// The interleaved static-mesh vertex (`InterleavedVertexLayout`) as the shaders see it.
nonisolated public enum StaticVertexLayout: Sendable {
    public static let positionOffset = InterleavedVertexLayout.positionOffset
    public static let normalOffset = InterleavedVertexLayout.normalOffset
    public static let texcoordOffset = InterleavedVertexLayout.texcoordOffset
    public static let colorOffset = InterleavedVertexLayout.colorOffset
    public static let stride = InterleavedVertexLayout.stride

    public static func vertexDescriptor() -> MTLVertexDescriptor {
        let descriptor = MTLVertexDescriptor()
        let buffer = BufferIndex.vertices.rawValue

        func set(_ attribute: VertexAttribute, _ format: MTLVertexFormat, _ offset: Int) {
            descriptor.attributes[attribute.rawValue].format = format
            descriptor.attributes[attribute.rawValue].offset = offset
            descriptor.attributes[attribute.rawValue].bufferIndex = buffer
        }
        set(.position, .float3, positionOffset)
        set(.normal, .float3, normalOffset)
        set(.texcoord, .float2, texcoordOffset)
        set(.color, .float4, colorOffset)

        descriptor.layouts[buffer].stride = stride
        descriptor.layouts[buffer].stepRate = 1
        descriptor.layouts[buffer].stepFunction = .perVertex
        return descriptor
    }

    public static func interleave(_ mesh: Mesh) -> [Float] {
        InterleavedVertexLayout.interleave(mesh)
    }
}

/// Terrain vertex layout: the static interleaved stream plus a second buffer
/// (BufferIndexTerrainWeights) carrying two float4 splat-weight lanes per
/// vertex — up to TerrainConstantMaxLayers (8) ATXT layer opacities. Kept as
/// a parallel stream instead of forking the 48-byte static layout so
/// RenderMesh upload and StaticVertexLayout stay untouched
/// (docs/opensky/rendering/scene-drawing.md, terrain splat section).
nonisolated public enum TerrainVertexLayout: Sendable {
    /// Two tightly packed float4 lanes per vertex.
    public static let weightsStride = 32

    public static func vertexDescriptor() -> MTLVertexDescriptor {
        let descriptor = StaticVertexLayout.vertexDescriptor()
        let buffer = BufferIndex.terrainWeights.rawValue

        func set(_ attribute: VertexAttribute, _ offset: Int) {
            descriptor.attributes[attribute.rawValue].format = .float4
            descriptor.attributes[attribute.rawValue].offset = offset
            descriptor.attributes[attribute.rawValue].bufferIndex = buffer
        }
        set(.layerWeights0, 0)
        set(.layerWeights1, 16)

        descriptor.layouts[buffer].stride = weightsStride
        descriptor.layouts[buffer].stepRate = 1
        descriptor.layouts[buffer].stepFunction = .perVertex
        return descriptor
    }
}

/// One mesh's GPU residence: interleaved vertex buffer + uint16 index
/// buffer, plus the mesh-local -> model-root transform and material slot
/// carried over from the engine Mesh.
nonisolated public final class RenderMesh: Sendable {
    public let name: String?
    public let vertexCount: Int
    public let vertexBuffer: any MTLBuffer
    public let indexBuffer: any MTLBuffer
    public let indexCount: Int
    /// See `Mesh.lodIndexCounts`.
    public let lodIndexCounts: [Int]
    /// See `Mesh.objectLODSegment`.
    public let objectLODSegment: Int?
    /// See `Mesh.billboard`. The static vertex shader turns the mesh by it.
    public let billboard: MeshBillboard?
    /// See `Mesh.multiBound`. The scene pass culls the mesh by it.
    public let multiBound: MeshMultiBound?
    public let skinningBuffer: any MTLBuffer?
    public let boneMatrixBuffer: any MTLBuffer?
    /// Each bone's bind pivot, a float4 per bone, for the tree bone motion; nil without a
    /// skinning palette.
    public let bonePivotBuffer: (any MTLBuffer)?
    /// See `MeshTreeBones.movingCount`; 0 for a mesh that is not a tree's skin.
    public let movingTreeBones: Int
    private let skinningPalette: SkinningPalette?
    /// The palette with the bones of the model's own graph, such as a drawn bow's.
    private let bentPalette = Mutex<SkinningPalette?>(nil)
    /// Written on the main actor after the build queue hands the mesh over.
    private let boneMatrices: Mutex<[float4x4]>
    /// The skeleton this mesh last bound to and where each palette bone reads from it.
    private let skeletonBinding = Mutex<(bones: SkeletonBoneIndex, indices: [Int])?>(nil)

    public var isSkinned: Bool {
        skinningBuffer != nil
    }

    /// The skin's bones and bind data, or nil for a mesh that is not skinned.
    public var skinning: SkinningPalette? {
        skinningPalette
    }

    /// Mesh-local -> model-root transform (see Geometry/Mesh.swift).
    public let localTransform: float4x4
    /// Mesh-local bounds retained for vertex effects that need normalized
    /// height (grass sway). RenderModel also retains model-root bounds for
    /// placement culling through MeshLibrary.
    public let localBounds: ModelBounds
    /// Index into the owning model's materials.
    public let materialSlot: Int
    /// UV units per mesh-local unit, for texture streaming.
    public let uvPerUnit: Float

    public init(device: any MTLDevice, mesh: Mesh) throws {
        guard
            !mesh.positions.isEmpty, !mesh.indices.isEmpty,
            let localBounds = ModelBounds.containing(mesh.positions)
        else {
            throw RenderMeshError.emptyMesh
        }
        if let bad = mesh.indices.first(where: { Int($0) >= mesh.positions.count }) {
            throw RenderMeshError.indexOutOfRange(
                index: bad,
                vertexCount: mesh.positions.count
            )
        }

        let vertices = StaticVertexLayout.interleave(mesh)
        let skinBuffers = try Self.makeSkinBuffers(device: device, mesh: mesh)
        guard
            let vertexBuffer = unsafe device.makeBuffer(
                bytes: vertices,
                length: vertices.count * MemoryLayout<Float>.size,
                options: .storageModeShared
            ),
            let indexBuffer = unsafe device.makeBuffer(
                bytes: mesh.indices,
                length: mesh.indices.count * MemoryLayout<UInt16>.size,
                options: .storageModeShared
            ) else { throw RenderMeshError.bufferAllocationFailed }
        vertexBuffer.label = "\(mesh.name ?? "mesh").vertices"
        indexBuffer.label = "\(mesh.name ?? "mesh").indices"

        name = mesh.name
        vertexCount = mesh.positions.count
        self.vertexBuffer = vertexBuffer
        self.indexBuffer = indexBuffer
        indexCount = mesh.indices.count
        lodIndexCounts = mesh.lodIndexCounts
        objectLODSegment = mesh.objectLODSegment
        billboard = mesh.skinning == nil ? mesh.billboard : nil
        multiBound = mesh.skinning == nil ? mesh.multiBound : nil
        skinningBuffer = skinBuffers.attributes
        boneMatrixBuffer = skinBuffers.matrices
        bonePivotBuffer = skinBuffers.pivots
        movingTreeBones = Int(mesh.skinning?.treeBones?.movingCount ?? 0)
        skinningPalette = skinBuffers.palette
        boneMatrices = Mutex(mesh.skinning?.bindPoseMatrices ?? [])
        localTransform = mesh.transform
        self.localBounds = localBounds
        materialSlot = mesh.materialSlot
        uvPerUnit = MeshUVDensity.uvPerUnit(
            positions: mesh.positions, uvs: mesh.uvs, indices: mesh.indices
        )
    }

    /// A static mesh whose buffers a loader fills from a cached model's ready bytes.
    init(
        layout: ReadyMeshLayout, bounds: ModelBounds, vertexBuffer: any MTLBuffer,
        indexBuffer: any MTLBuffer
    ) {
        name = layout.name
        vertexCount = layout.vertexCount
        self.vertexBuffer = vertexBuffer
        self.indexBuffer = indexBuffer
        indexCount = layout.indexCount
        lodIndexCounts = layout.lodIndexCounts
        objectLODSegment = layout.objectLODSegment
        billboard = layout.billboard
        multiBound = layout.multiBound
        skinningBuffer = nil
        boneMatrixBuffer = nil
        bonePivotBuffer = nil
        movingTreeBones = 0
        skinningPalette = nil
        boneMatrices = Mutex([])
        localTransform = layout.transform
        localBounds = bounds
        materialSlot = layout.materialSlot
        uvPerUnit = layout.uvPerUnit
    }

    /// The same geometry with its own palette, so one actor's pose does not move
    /// another actor drawn with the same cached model. A static mesh is returned as is.
    public func posableCopy(device: any MTLDevice) -> RenderMesh {
        guard
            let skinningPalette,
            let source = boneMatrixBuffer,
            let matrices = device.makeBuffer(length: source.length, options: .storageModeShared)
        else { return self }
        matrices.label = source.label
        let bind = skinningPalette.bindPoseMatrices
        let slotBytes = bind.count * MemoryLayout<float4x4>.stride
        for slot in 0 ..< source.length / max(slotBytes, 1) {
            unsafe matrices.contents().advanced(by: slot * slotBytes)
                .copyMemory(from: bind, byteCount: slotBytes)
        }
        return RenderMesh(copying: self, boneMatrixBuffer: matrices, palette: skinningPalette)
    }

    private init(
        copying source: RenderMesh, boneMatrixBuffer: any MTLBuffer, palette: SkinningPalette
    ) {
        name = source.name
        vertexCount = source.vertexCount
        vertexBuffer = source.vertexBuffer
        indexBuffer = source.indexBuffer
        indexCount = source.indexCount
        lodIndexCounts = source.lodIndexCounts
        objectLODSegment = source.objectLODSegment
        billboard = source.billboard
        multiBound = source.multiBound
        skinningBuffer = source.skinningBuffer
        self.boneMatrixBuffer = boneMatrixBuffer
        bonePivotBuffer = source.bonePivotBuffer
        movingTreeBones = source.movingTreeBones
        skinningPalette = palette
        boneMatrices = Mutex(palette.bindPoseMatrices)
        localTransform = source.localTransform
        localBounds = source.localBounds
        materialSlot = source.materialSlot
        uvPerUnit = source.uvPerUnit
    }

    private struct SkinBuffers {
        let attributes: any MTLBuffer?
        let matrices: any MTLBuffer?
        let palette: SkinningPalette?
        var pivots: (any MTLBuffer)?
    }

    private static func makeSkinBuffers(
        device: any MTLDevice,
        mesh: Mesh
    ) throws -> SkinBuffers {
        guard let skinning = mesh.skinning else {
            return SkinBuffers(attributes: nil, matrices: nil, palette: nil, pivots: nil)
        }
        guard
            skinning.weights.count == mesh.positions.count,
            skinning.boneIndices.count == mesh.positions.count,
            !skinning.bindPoseMatrices.isEmpty
        else { throw RenderMeshError.invalidSkinningData }
        let boneCount = skinning.bindPoseMatrices.count
        let allIndices = skinning.boneIndices.flatMap { [$0.x, $0.y, $0.z, $0.w] }
        if let index = allIndices.first(where: { Int($0) >= boneCount }) {
            throw RenderMeshError.boneIndexOutOfRange(
                index: index,
                boneCount: boneCount
            )
        }
        let vertices = zip(skinning.weights, skinning.boneIndices).map(SkinVertex.init)
        guard
            let attributes = unsafe device.makeBuffer(
                bytes: vertices,
                length: vertices.count * MemoryLayout<SkinVertex>.stride,
                options: .storageModeShared
            ),
            let matrices = device.makeBuffer(
                length: skinning.bindPoseMatrices.count * MemoryLayout<float4x4>.stride
                    * GPUFactory.maxFramesInFlight,
                options: .storageModeShared
            )
        else { throw RenderMeshError.bufferAllocationFailed }
        attributes.label = "\(mesh.name ?? "mesh").skin-vertices"
        matrices.label = "\(mesh.name ?? "mesh").bone-palettes"
        for slot in 0 ..< GPUFactory.maxFramesInFlight {
            unsafe matrices.contents().advanced(
                by: slot * skinning.bindPoseMatrices.count * MemoryLayout<float4x4>.stride
            ).copyMemory(
                from: skinning.bindPoseMatrices,
                byteCount: skinning.bindPoseMatrices.count * MemoryLayout<float4x4>.stride
            )
        }
        let palette = SkinningPalette(skinning)
        let pivots = palette.map { palette in
            palette.bindBonePivots.enumerated().map { index, pivot in
                SIMD4<Float>(pivot, skinning.treeBoneLink(of: index))
            }
        }
        let pivotBuffer = pivots.flatMap { values in
            unsafe device.makeBuffer(
                bytes: values, length: values.count * MemoryLayout<SIMD4<Float>>.stride,
                options: .storageModeShared
            )
        }
        pivotBuffer?.label = "\(mesh.name ?? "mesh").bone-pivots"
        return SkinBuffers(
            attributes: attributes, matrices: matrices, palette: palette, pivots: pivotBuffer
        )
    }
}

nonisolated extension RenderMesh {
    /// Places the model's own bones, in the space of its root, from the next pose on.
    public func bendModelBones(_ bones: [String: float4x4]) {
        guard let bent = skinningPalette?.bending(bones) else { return }
        bentPalette.withLock { $0 = bent }
    }

    public func hasSkinBone(named name: String) -> Bool {
        skinningPalette?.boneNames.contains { $0.caseInsensitiveCompare(name) == .orderedSame }
            ?? false
    }

    /// Refreshes CPU palette from an animated skeleton world pose. Unmatched
    /// helper/NIF-only bones keep their verified bind matrix.
    @discardableResult
    func updateSkinningPose(_ transformsByName: [String: float4x4]) -> Int {
        guard let palette = bentPalette.withLock({ $0 }) ?? skinningPalette else { return 0 }
        let posed = palette.posed(by: transformsByName)
        boneMatrices.withLock { $0 = posed.matrices }
        return posed.matchedBoneCount
    }

    /// The same refresh from a pose in skeleton bone order. The palette maps its bones
    /// to that skeleton once, so a frame hashes no bone names.
    @discardableResult
    public func updateSkinningPose(_ pose: SkeletonPose) -> Int {
        guard let palette = bentPalette.withLock({ $0 }) ?? skinningPalette else { return 0 }
        let indices = skeletonBinding.withLock { binding in
            if let binding, binding.bones === pose.bones {
                return binding.indices
            }
            let indices = palette.skeletonIndices(in: pose.bones)
            binding = (pose.bones, indices)
            return indices
        }
        return boneMatrices.withLock { palette.pose(pose, through: indices, into: &$0) }
    }

    /// The skin's posed bone spheres merged, before `localTransform`; nil for a mesh
    /// without a skin or without bone spheres. See docs/skyrim/rendering/actor-culling.md.
    public var posedBound: BoundingSphere? {
        guard let palette = skinningPalette, !palette.boneSpheres.isEmpty else { return nil }
        return boneMatrices.withLock { palette.bound(of: $0) }
    }

    /// Restores verified NIF bind matrices for actor-animation A/B. Returns
    /// palette size so live inspection can prove resident skinning work ran.
    @discardableResult
    public func resetSkinningPose() -> Int {
        guard let palette = skinningPalette else { return 0 }
        boneMatrices.withLock { $0 = palette.bindPoseMatrices }
        return palette.bindPoseMatrices.count
    }

    /// Copies current CPU palette into this frame-in-flight slot immediately
    /// before encoding, so CPU updates never race prior GPU frames.
    public func prepareBoneMatrices(slot: Int) {
        guard let buffer = boneMatrixBuffer else { return }
        boneMatrices.withLock { matrices in
            guard !matrices.isEmpty else { return }
            let offset = slot * matrices.count * MemoryLayout<float4x4>.stride
            unsafe buffer.contents().advanced(by: offset).copyMemory(
                from: matrices,
                byteCount: matrices.count * MemoryLayout<float4x4>.stride
            )
        }
    }

    public func boneMatrixOffset(slot: Int) -> Int {
        slot * boneMatrices.withLock { $0.count } * MemoryLayout<float4x4>.stride
    }
}

nonisolated extension RenderMesh {
    var currentBoneMatrices: [float4x4] {
        boneMatrices.withLock { $0 }
    }
}
