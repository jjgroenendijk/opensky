// Synthetic NIF byte builder shared by NIF parser tests. Fixtures are built
// in code — never extracted game files (AGENTS.md "Legal & IP boundary").
// Layouts follow NifTools nif.xml (Header, BSStreamHeader, Footer,
// NiObjectNET, NiAVObject, NiNode, BSTriShape, BSVertexDataSSE); see
// docs/skyrim/formats/nif.md.

public import Foundation
import simd

public enum NIFFixture: Sendable {
    public static let versionLine = "Gamebryo File Format, Version 20.2.0.7"
    public static let version: UInt32 = 0x1402_0007

    /// One block as fed to `header(blocks:)`: type name + raw payload bytes.
    public struct Block: Sendable {
        public let type: String
        public let data: Data
        /// Set to test the PhysX flag bit on the block type index.
        public var physXFlag = false

        public init(_ type: String, _ data: Data, physXFlag: Bool = false) {
            self.type = type
            self.data = data
            self.physXFlag = physXFlag
        }
    }

    /// uint32 length + bytes, no terminator (nif.xml SizedString).
    public static func sizedString(_ string: String) -> Data {
        sizedString(raw: Data(string.utf8))
    }

    /// SizedString from raw bytes — for garbage-byte decode tests.
    public static func sizedString(raw bytes: Data) -> Data {
        var out = Data()
        out.appendUInt32(UInt32(bytes.count))
        out.append(bytes)
        return out
    }

    /// byte length including a trailing null (nif.xml ExportString).
    public static func exportString(_ string: String) -> Data {
        var out = Data([UInt8(string.utf8.count + 1)])
        out.append(Data(string.utf8))
        out.append(0)
        return out
    }

    /// Header bytes. Block type table is derived from `blocks` in first-seen
    /// order. `userVersion` >= 3 emits a BSStreamHeader.
    public static func header(
        versionLine: String = versionLine,
        version: UInt32 = version,
        endian: UInt8 = 1,
        userVersion: UInt32 = 12,
        bsVersion: UInt32 = 100,
        blocks: [Block] = [],
        strings: [String] = [],
        groups: [UInt32] = []
    ) -> Data {
        var types: [String] = []
        for block in blocks where !types.contains(block.type) {
            types.append(block.type)
        }

        var out = Data(versionLine.utf8)
        out.append(0x0A)
        out.appendUInt32(version)
        out.append(endian)
        out.appendUInt32(userVersion)
        out.appendUInt32(UInt32(blocks.count))
        if userVersion >= 3 {
            out.appendUInt32(bsVersion)
            out.append(exportString("OpenSky Tests"))
            out.append(exportString(""))
            out.append(exportString(""))
        }
        out.appendUInt16(UInt16(types.count))
        for type in types {
            out.append(sizedString(type))
        }
        for block in blocks {
            let index = UInt16(types.firstIndex(of: block.type) ?? 0)
            out.appendUInt16(block.physXFlag ? index | 0x8000 : index)
        }
        for block in blocks {
            out.appendUInt32(UInt32(block.data.count))
        }
        out.appendUInt32(UInt32(strings.count))
        out.appendUInt32(UInt32(strings.map(\.utf8.count).max() ?? 0))
        for string in strings {
            out.append(sizedString(string))
        }
        out.appendUInt32(UInt32(groups.count))
        for group in groups {
            out.appendUInt32(group)
        }
        return out
    }

    /// NiObjectNET + NiAVObject prefix bytes shared by node + shape payload
    /// builders (Skyrim stream: uint32 flags, no property list). Rotation is
    /// nine floats in file order m11 m21 m31 | m12 m22 m32 | m13 m23 m33
    /// (nif.xml Matrix33). NIF multiplies row vectors, so each group of three
    /// is one *row* of the engine-convention rotation the decoder produces.
    public static func avObjectPrefix(
        nameIndex: UInt32 = 0xFFFF_FFFF,
        extraDataRefs: [Int32] = [],
        controllerRef: Int32 = -1,
        flags: UInt32 = 0xE,
        translation: SIMD3<Float> = .zero,
        rotationRows: [Float] = [1, 0, 0, 0, 1, 0, 0, 0, 1],
        scale: Float = 1,
        collisionRef: Int32 = -1
    ) -> Data {
        var out = Data()
        out.appendUInt32(nameIndex)
        out.appendUInt32(UInt32(extraDataRefs.count))
        for ref in extraDataRefs {
            out.appendUInt32(UInt32(bitPattern: ref))
        }
        out.appendUInt32(UInt32(bitPattern: controllerRef))
        out.appendUInt32(flags)
        out.appendFloat32(translation.x)
        out.appendFloat32(translation.y)
        out.appendFloat32(translation.z)
        for element in rotationRows {
            out.appendFloat32(element)
        }
        out.appendFloat32(scale)
        out.appendUInt32(UInt32(bitPattern: collisionRef))
        return out
    }
}

extension NIFFixture {
    /// NiNode payload: AV-object prefix, children refs, effects refs.
    public static func niNode(
        prefix: Data = avObjectPrefix(),
        children: [Int32] = [],
        effects: [Int32] = []
    ) -> Data {
        var out = prefix
        out.appendUInt32(UInt32(children.count))
        for child in children {
            out.appendUInt32(UInt32(bitPattern: child))
        }
        out.appendUInt32(UInt32(effects.count))
        for effect in effects {
            out.appendUInt32(UInt32(bitPattern: effect))
        }
        return out
    }

    /// nif.xml NiSwitchNode: the NiNode fields, then uint16 flags and uint32 index.
    public static func niSwitchNode(
        children: [Int32],
        activeIndex: UInt32,
        flags: UInt16 = 3
    ) -> Data {
        var out = niNode(children: children)
        out.appendUInt16(flags)
        out.appendUInt32(activeIndex)
        return out
    }

    /// nif.xml NiTransform: Matrix33, translation, scale. Row-vector rotation,
    /// same as `avObjectPrefix`.
    public static func niTransform(
        translation: SIMD3<Float> = .zero,
        rotationRows: [Float] = [1, 0, 0, 0, 1, 0, 0, 0, 1],
        scale: Float = 1
    ) -> Data {
        var out = Data()
        for element in rotationRows {
            out.appendFloat32(element)
        }
        out.appendFloat32(translation.x)
        out.appendFloat32(translation.y)
        out.appendFloat32(translation.z)
        out.appendFloat32(scale)
        return out
    }

    public static func skinInstance(
        dataRef: Int32,
        partitionRef: Int32,
        skeletonRootRef: Int32,
        boneRefs: [Int32],
        bodyPartitions: [(flags: UInt16, bodyPart: UInt16)] = []
    ) -> Data {
        var out = Data()
        out.appendUInt32(UInt32(bitPattern: dataRef))
        out.appendUInt32(UInt32(bitPattern: partitionRef))
        out.appendUInt32(UInt32(bitPattern: skeletonRootRef))
        out.appendUInt32(UInt32(boneRefs.count))
        for ref in boneRefs {
            out.appendUInt32(UInt32(bitPattern: ref))
        }
        out.appendUInt32(UInt32(bodyPartitions.count))
        for partition in bodyPartitions {
            out.appendUInt16(partition.flags)
            out.appendUInt16(partition.bodyPart)
        }
        return out
    }

    public static func skinData(
        rootParentToSkin: Data = niTransform(),
        boneTransforms: [Data],
        vertexWeights: [[(vertex: UInt16, weight: Float)]],
        boneBound: SIMD4<Float> = .zero
    ) -> Data {
        precondition(boneTransforms.count == vertexWeights.count)
        var out = rootParentToSkin
        out.appendUInt32(UInt32(boneTransforms.count))
        out.append(1) // has vertex weights
        for (transform, weights) in zip(boneTransforms, vertexWeights) {
            out.append(transform)
            for lane in 0 ..< 4 {
                out.appendFloat32(boneBound[lane]) // NiBound center, then radius
            }
            out.appendUInt16(UInt16(weights.count))
            for weight in weights {
                out.appendUInt16(weight.vertex)
                out.appendFloat32(weight.weight)
            }
        }
        return out
    }

    /// One vertex|uvs|skinned BSVertexDataSSE record (32 bytes).
    public static func skinnedVertex(
        position: SIMD3<Float>,
        uv: SIMD2<Float> = .zero,
        weights: SIMD4<Float> = SIMD4(1, 0, 0, 0),
        boneIndices: SIMD4<UInt8> = .zero
    ) -> Data {
        var out = Data()
        out.appendFloat32(position.x)
        out.appendFloat32(position.y)
        out.appendFloat32(position.z)
        out.appendUInt32(0)
        out.appendFloat16(uv.x)
        out.appendFloat16(uv.y)
        for weight in [weights.x, weights.y, weights.z, weights.w] {
            out.appendFloat16(weight)
        }
        out.append(contentsOf: [
            boneIndices.x, boneIndices.y, boneIndices.z, boneIndices.w
        ])
        return out
    }

    /// BSVertexDataSSE record without the vertex lane. FaceGen dynamic
    /// shapes put positions in their Vector4 tail, while NiSkinPartition
    /// retains UV/normal/influence lanes under attributes 0x4A.
    public static func dynamicSkinAttributesVertex(
        uv: SIMD2<Float>,
        weights: SIMD4<Float> = SIMD4(1, 0, 0, 0),
        boneIndices: SIMD4<UInt8> = .zero
    ) -> Data {
        var out = Data()
        out.appendFloat16(uv.x)
        out.appendFloat16(uv.y)
        out.append(contentsOf: [128, 128, 255, 128]) // +Z normal + bitangent Y
        for weight in [weights.x, weights.y, weights.z, weights.w] {
            out.appendFloat16(weight)
        }
        out.append(contentsOf: [
            boneIndices.x, boneIndices.y, boneIndices.z, boneIndices.w
        ])
        return out
    }

    /// SSE NiSkinPartition with one unstripped hardware partition. `triangles`
    /// are both local faces + global triangle-copy indices because this
    /// fixture uses an identity vertex map.
    public static func skinPartition(
        vertexRecords: [Data],
        topLevelVertexRecords: [Data]? = nil,
        triangles: [UInt16],
        bonePalette: [UInt16],
        skin: (weights: [SIMD4<Float>], boneIndices: [SIMD4<UInt8>]),
        attributes: UInt16 = 0x43,
        strideDwords: Int = 8,
        globalVertexBuffer: Bool = false
    ) -> Data {
        let (weights, boneIndices) = (skin.weights, skin.boneIndices)
        precondition(vertexRecords.count == weights.count)
        precondition(vertexRecords.count == boneIndices.count)
        let topLevelRecords = topLevelVertexRecords ?? vertexRecords
        let desc = UInt64(strideDwords & 0xF) | UInt64(attributes) << 44
        var out = Data()
        out.appendUInt32(1) // partition count
        out.appendUInt32(UInt32(topLevelRecords.reduce(0) { $0 + $1.count }))
        out.appendUInt32(UInt32(strideDwords * 4))
        out.appendUInt64(desc)
        for vertex in topLevelRecords {
            out.append(vertex)
        }

        out.appendUInt16(UInt16(vertexRecords.count))
        out.appendUInt16(UInt16(triangles.count / 3))
        out.appendUInt16(UInt16(bonePalette.count))
        out.appendUInt16(0) // strips
        out.appendUInt16(4) // weights per vertex
        for bone in bonePalette {
            out.appendUInt16(bone)
        }
        out.append(1) // has vertex map
        for vertex in vertexRecords.indices {
            out.appendUInt16(UInt16(vertex))
        }
        out.append(1) // has vertex weights
        for vertexWeights in weights {
            for weight in [
                vertexWeights.x, vertexWeights.y, vertexWeights.z, vertexWeights.w
            ] {
                out.appendFloat32(weight)
            }
        }
        out.append(1) // has faces
        for index in triangles {
            out.appendUInt16(index)
        }
        out.append(1) // has bone indices
        for indices in boneIndices {
            out.append(contentsOf: [indices.x, indices.y, indices.z, indices.w])
        }
        out.append(0) // LOD
        out.append(globalVertexBuffer ? 1 : 0) // global VB
        out.appendUInt64(desc)
        for index in triangles {
            out.appendUInt16(index)
        }
        return out
    }

    /// BSTriShape payload (SSE stream layout). `vertexRecords` are raw
    /// per-vertex bytes so tests state the interleaved layout explicitly;
    /// the BSVertexDesc is assembled from `attributes` + `strideDwords`.
    public static func bsTriShape(
        prefix: Data = avObjectPrefix(),
        center: SIMD3<Float> = .zero,
        radius: Float = 0,
        skinRef: Int32 = -1,
        shaderPropertyRef: Int32 = -1,
        alphaPropertyRef: Int32 = -1,
        attributes: UInt16,
        strideDwords: Int,
        vertexRecords: [Data] = [],
        vertexCountOverride: Int? = nil,
        triangles: [UInt16] = [],
        dataSizeOverride: Int? = nil,
        particleData: Data = Data()
    ) -> Data {
        var out = prefix
        out.appendFloat32(center.x)
        out.appendFloat32(center.y)
        out.appendFloat32(center.z)
        out.appendFloat32(radius)
        out.appendUInt32(UInt32(bitPattern: skinRef))
        out.appendUInt32(UInt32(bitPattern: shaderPropertyRef))
        out.appendUInt32(UInt32(bitPattern: alphaPropertyRef))
        out.appendUInt64(UInt64(strideDwords & 0xF) | UInt64(attributes) << 44)
        out.appendUInt16(UInt16(triangles.count / 3))
        out.appendUInt16(UInt16(vertexCountOverride ?? vertexRecords.count))
        let dataSize = dataSizeOverride
            ?? vertexRecords.reduce(0) { $0 + $1.count } + triangles.count * 2
        out.appendUInt32(UInt32(dataSize))
        for record in vertexRecords {
            out.append(record)
        }
        for index in triangles {
            out.appendUInt16(index)
        }
        out.appendUInt32(UInt32(particleData.count))
        out.append(particleData)
        return out
    }

    /// BSDynamicTriShape appends byte size + one float4 per inherited vertex.
    public static func bsDynamicTriShape(
        inherited: Data,
        positions: [SIMD3<Float>],
        byteCountOverride: Int? = nil
    ) -> Data {
        var out = inherited
        out.appendUInt32(UInt32(byteCountOverride ?? positions.count * 16))
        for position in positions {
            out.appendFloat32(position.x)
            out.appendFloat32(position.y)
            out.appendFloat32(position.z)
            out.appendFloat32(1)
        }
        return out
    }

    /// NiObjectNET-only prefix (property blocks): name, extra refs, controller.
    public static func objectNETPrefix(
        nameIndex: UInt32 = 0xFFFF_FFFF,
        extraDataRefs: [Int32] = [],
        controllerRef: Int32 = -1
    ) -> Data {
        var out = Data()
        out.appendUInt32(nameIndex)
        out.appendUInt32(UInt32(extraDataRefs.count))
        for ref in extraDataRefs {
            out.appendUInt32(UInt32(bitPattern: ref))
        }
        out.appendUInt32(UInt32(bitPattern: controllerRef))
        return out
    }

    /// BSLightingShaderProperty payload, Skyrim stream layout. `tail` holds the
    /// two lighting effect floats, then the shader-type fields.
    public static func bsLightingShaderProperty(
        shaderType: UInt32 = 0,
        nameIndex: UInt32 = 0xFFFF_FFFF,
        controllerRef: Int32 = -1,
        shaderFlags1: UInt32 = 0x8240_0301,
        shaderFlags2: UInt32 = 0x8021,
        uvOffset: SIMD2<Float> = .zero,
        uvScale: SIMD2<Float> = SIMD2(1, 1),
        textureSetRef: Int32 = -1,
        emissiveColor: SIMD3<Float> = .zero,
        emissiveMultiple: Float = 1,
        clampMode: UInt32 = 3,
        alpha: Float = 1,
        refractionStrength: Float = 0,
        glossiness: Float = 80,
        specularColor: SIMD3<Float> = SIMD3(1, 1, 1),
        specularStrength: Float = 1,
        tail: Data = Data(count: 8)
    ) -> Data {
        var out = Data()
        out.appendUInt32(shaderType)
        out.append(objectNETPrefix(nameIndex: nameIndex, controllerRef: controllerRef))
        out.appendUInt32(shaderFlags1)
        out.appendUInt32(shaderFlags2)
        out.appendFloat32(uvOffset.x)
        out.appendFloat32(uvOffset.y)
        out.appendFloat32(uvScale.x)
        out.appendFloat32(uvScale.y)
        out.appendUInt32(UInt32(bitPattern: textureSetRef))
        out.appendFloat32(emissiveColor.x)
        out.appendFloat32(emissiveColor.y)
        out.appendFloat32(emissiveColor.z)
        out.appendFloat32(emissiveMultiple)
        out.appendUInt32(clampMode)
        out.appendFloat32(alpha)
        out.appendFloat32(refractionStrength)
        out.appendFloat32(glossiness)
        out.appendFloat32(specularColor.x)
        out.appendFloat32(specularColor.y)
        out.appendFloat32(specularColor.z)
        out.appendFloat32(specularStrength)
        out.append(tail)
        return out
    }

    /// BSShaderTextureSet payload: uint32 count + SizedString paths.
    public static func bsShaderTextureSet(paths: [String]) -> Data {
        var out = Data()
        out.appendUInt32(UInt32(paths.count))
        for path in paths {
            out.append(sizedString(path))
        }
        return out
    }

    /// NiAlphaProperty payload: NiObjectNET prefix + flags + threshold.
    public static func niAlphaProperty(
        nameIndex: UInt32 = 0xFFFF_FFFF,
        flags: UInt16,
        threshold: UInt8
    ) -> Data {
        var out = objectNETPrefix(nameIndex: nameIndex)
        out.appendUInt16(flags)
        out.append(threshold)
        return out
    }

    /// Full file: header, block payloads back to back, footer roots.
    public static func file(
        blocks: [Block],
        strings: [String] = [],
        groups: [UInt32] = [],
        roots: [Int32] = [0]
    ) -> Data {
        var out = header(blocks: blocks, strings: strings, groups: groups)
        for block in blocks {
            out.append(block.data)
        }
        out.appendUInt32(UInt32(roots.count))
        for root in roots {
            out.appendUInt32(UInt32(bitPattern: root))
        }
        return out
    }
}

extension NIFFixture {
    private static let staticAttributes: UInt16 = 0x1B
    private static let staticStrideDwords = 7

    /// Minimal one-triangle static shape payload.
    public static func staticTriangleShape(
        prefix: Data = NIFFixture.avObjectPrefix(),
        skinRef: Int32 = -1,
        shaderPropertyRef: Int32 = -1,
        alphaPropertyRef: Int32 = -1,
        vertexCount: Int = 3
    ) -> Data {
        var record = Data()
        record.appendFloat32(1)
        record.appendFloat32(2)
        record.appendFloat32(3)
        record.appendFloat32(0) // bitangent X
        record.appendFloat16(0)
        record.appendFloat16(0)
        record.append(contentsOf: [128, 128, 255, 128]) // normal + bitangent Y
        record.append(contentsOf: [255, 128, 128, 128]) // tangent + bitangent Z
        return NIFFixture.bsTriShape(
            prefix: prefix,
            skinRef: skinRef,
            shaderPropertyRef: shaderPropertyRef,
            alphaPropertyRef: alphaPropertyRef,
            attributes: Self.staticAttributes,
            strideDwords: Self.staticStrideDwords,
            vertexRecords: Array(repeating: record, count: vertexCount),
            triangles: [0, 1, 2]
        )
    }
}
