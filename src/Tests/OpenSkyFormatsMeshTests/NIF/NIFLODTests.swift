import Foundation
@testable import OpenSkyFormatsCore
@testable import OpenSkyFormatsMesh
import OpenSkyFormatsTesting
import OpenSkyTagsTesting
import simd
import Testing

@Suite(.tags(.parser))
struct NIFLODTests {
    private static let attributes: UInt16 = 0x3

    private func header(strings: [String] = []) throws -> NIFHeader {
        var reader = BinaryReader(NIFFixture.header(strings: strings))
        return try NIFHeader(reader: &reader)
    }

    private func shape(nameIndex: UInt32 = .max, shaderPropertyRef: Int32 = -1) -> Data {
        let vertex = Data(count: 20)
        return NIFFixture.bsTriShape(
            prefix: NIFFixture.avObjectPrefix(nameIndex: nameIndex),
            shaderPropertyRef: shaderPropertyRef,
            attributes: Self.attributes,
            strideDwords: 5,
            vertexRecords: [vertex, vertex, vertex],
            triangles: [0, 1, 2]
        )
    }

    private func multiBoundNode(
        nameIndex: UInt32,
        children: [Int32],
        boundRef: Int32 = -1
    ) -> Data {
        var data = NIFFixture.niNode(
            prefix: NIFFixture.avObjectPrefix(nameIndex: nameIndex),
            children: children
        )
        data.appendUInt32(UInt32(bitPattern: boundRef))
        data.appendUInt32(1)
        return data
    }

    @Test func decodesMultiBoundBlocks() throws {
        let node = try NIFMultiBoundNode(
            data: multiBoundNode(nameIndex: 0, children: [2, -1], boundRef: 4),
            header: header(strings: ["chunk"])
        )
        #expect(node.object.name == "chunk")
        #expect(node.children == [2, -1])
        #expect(node.multiBoundRef == 4)
        #expect(node.cullingMode == 1)

        var bound = Data()
        bound.appendUInt32(7)
        #expect(try NIFMultiBound(data: bound).dataRef == 7)

        var aabb = Data()
        for value: Float in [1, 2, 3, 4, 5, 6] {
            aabb.appendFloat32(value)
        }
        var reader = BinaryReader(aabb)
        let parsed = try NIFMultiBoundBox(reader: &reader, oriented: false)
        #expect(parsed.center == SIMD3(1, 2, 3))
        #expect(parsed.extent == SIMD3(4, 5, 6))
        #expect(parsed.rotation == matrix_identity_float3x3)
    }

    @Test func decodesSubIndexSegmentsAndFlattensShape() throws {
        var payload = shape(shaderPropertyRef: 1)
        payload.appendUInt32(1)
        payload.append(0xA5)
        payload.appendUInt32(0)
        payload.appendUInt32(1)
        let file = try NIFFile(data: NIFFixture.file(blocks: [
            .init("BSSubIndexTriShape", payload),
            .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
        ]))
        let parsed = try NIFSubIndexTriShape(data: payload, header: file.header)
        #expect(parsed.segments.map(\.flags) == [0xA5])
        #expect(parsed.segments.map(\.startIndex) == [0])
        #expect(parsed.segments.map(\.primitiveCount) == [1])
        #expect(try file.model().meshes.map(\.objectLODSegment) == [nil])
    }

    @Test func largeReferenceShapeSplitsIntoOneMeshPerFilledSegment() throws {
        let vertex = Data(count: 20)
        var payload = NIFFixture.bsTriShape(
            prefix: NIFFixture.avObjectPrefix(nameIndex: 0, extraDataRefs: [2]),
            shaderPropertyRef: 1,
            attributes: Self.attributes,
            strideDwords: 5,
            vertexRecords: Array(repeating: vertex, count: 6),
            triangles: [0, 1, 2, 3, 4, 5]
        )
        payload.appendUInt32(3)
        for (start, count) in [(UInt32(0), UInt32(1)), (0, 0), (3, 1)] {
            payload.append(0)
            payload.appendUInt32(start)
            payload.appendUInt32(count)
        }
        var largeReference = Data()
        largeReference.appendUInt32(.max)
        largeReference.append(1)
        let file = try NIFFile(data: NIFFixture.file(
            blocks: [
                .init("BSSubIndexTriShape", payload),
                .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty()),
                .init("BSDistantObjectLargeRefExtraData", largeReference)
            ],
            strings: ["obj-LargeRef"]
        ))
        let meshes = try file.model().meshes
        #expect(meshes.map(\.objectLODSegment) == [0, 2])
        #expect(meshes.map(\.positions.count) == [3, 3])
        #expect(meshes.map(\.indices) == [[0, 1, 2], [0, 1, 2]])
    }

    @Test func rejectsSubIndexSegmentOutsideTriangles() {
        var payload = shape()
        payload.appendUInt32(1)
        payload.append(0)
        payload.appendUInt32(3)
        payload.appendUInt32(1)
        #expect(throws: NIFError.self) {
            try NIFSubIndexTriShape(data: payload, header: header())
        }
    }

    /// A shape takes the box of the nearest node, and a turned box gets an upright one around it.
    @Test func aShapeKeepsTheBoxOfItsMultiBoundNode() throws {
        func ref(_ index: UInt32) -> Data {
            var data = Data()
            data.appendUInt32(index)
            return data
        }
        var box = Data()
        // A quarter turn about Z swaps the half sizes along X and Y.
        for value: Float in [1, 2, 3, 4, 5, 6, 0, 1, 0, -1, 0, 0, 0, 0, 1] {
            box.appendFloat32(value)
        }
        let file = try NIFFile(data: NIFFixture.file(
            blocks: [
                .init("BSMultiBoundNode", multiBoundNode(
                    nameIndex: 0, children: [1, 2], boundRef: 5
                )),
                .init("BSTriShape", shape(nameIndex: 1, shaderPropertyRef: 4)),
                .init("BSMultiBoundNode", multiBoundNode(nameIndex: 2, children: [3])),
                .init("BSTriShape", shape(nameIndex: 3, shaderPropertyRef: 4)),
                .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty()),
                .init("BSMultiBound", ref(6)),
                .init("BSMultiBoundOBB", box)
            ],
            strings: ["room", "wall", "corner", "stone"]
        ))
        let bounds = try file.model().meshes.map(\.multiBound)
        #expect(bounds.count == 2 && bounds[0] == bounds[1])
        #expect(bounds[0]?.center == SIMD3(1, 2, 3))
        #expect(bounds[0]?.halfSize == SIMD3(5, 4, 6))
    }

    @Test func waterSubtreeIsSkipped() throws {
        let file = try NIFFile(data: NIFFixture.file(
            blocks: [
                .init("BSMultiBoundNode", multiBoundNode(nameIndex: 0, children: [1, 2])),
                .init("BSTriShape", shape(nameIndex: 1, shaderPropertyRef: 4)),
                .init("BSMultiBoundNode", multiBoundNode(nameIndex: 2, children: [3])),
                .init("BSTriShape", shape(nameIndex: 3, shaderPropertyRef: 4)),
                .init("BSLightingShaderProperty", NIFFixture.bsLightingShaderProperty())
            ],
            strings: ["chunk", "land", "WATER", "water shape"]
        ))
        let model = try file.model()
        #expect(model.meshes.count == 1)
        #expect(model.meshes[0].name == "land")
    }
}
