// Leaf collision-shape payloads split from graph traversal for bounded,
// independently readable decoders. Layout references + policy:
// docs/skyrim/formats/nif-collision.md.

import Foundation
import OpenSkyFormatsCore
import simd

nonisolated extension NIFFile.CollisionDecoder {
    mutating func decodeLeafShape(
        block: NIFBlock,
        parent: float4x4
    ) throws -> [NIFCollisionShape] {
        switch block.typeName {
        case "bhkCompressedMeshShape":
            return try decodeCompressedShape(block: block, parent: parent)
        case "bhkPackedNiTriStripsShape":
            return try decodePackedShape(block: block, parent: parent)
        case "bhkNiTriStripsShape":
            return try decodeNiTriStripsShape(block: block, parent: parent)
        case "bhkConvexVerticesShape":
            return try [decodeConvexVertices(block: block, parent: parent)]
        case "bhkBoxShape":
            return try [decodeBox(block: block, parent: parent)]
        case "bhkSphereShape":
            return try [decodeSphere(block: block, parent: parent)]
        case "bhkCapsuleShape":
            return try [decodeCapsule(block: block, parent: parent)]
        case NIFCylinderShape.typeName:
            var reader = BinaryReader(block.data)
            let cylinder = try NIFCylinderShape(reader: &reader)
            return [NIFCollisionShape(
                transform: parent,
                geometry: cylinder.geometry,
                material: cylinder.material
            )]
        case NIFPlaneShape.typeName:
            var reader = BinaryReader(block.data)
            let plane = try NIFPlaneShape(reader: &reader)
            return [NIFCollisionShape(
                transform: parent,
                geometry: plane.geometry,
                material: plane.material
            )]
        default:
            unsupported[block.typeName, default: 0] += 1
            return []
        }
    }

    private func decodeCompressedShape(
        block: NIFBlock,
        parent: float4x4
    ) throws -> [NIFCollisionShape] {
        var reader = BinaryReader(block.data)
        reader.skip(16) // target, user data, radius, unknown float
        let scale = try reader.readVector4().xyz
        reader.skip(20) // radius copy + scale copy
        let dataRef = try reader.readNIFRef()
        guard
            let (_, dataBlock) = try resolvedBlock(dataRef),
            dataBlock.typeName == "bhkCompressedMeshShapeData"
        else {
            throw NIFError.malformed("compressed shape data ref is missing or wrong type")
        }
        return try NIFCompressedCollisionMesh.decode(
            data: dataBlock.data,
            shapeScale: scale
        ).map {
            var shape = NIFCollisionShape(
                transform: parent,
                geometry: .triangleSoup(vertices: $0.vertices, indices: $0.indices),
                material: $0.material
            )
            shape.welding = $0.welding
            return shape
        }
    }

    private func decodePackedShape(
        block: NIFBlock,
        parent: float4x4
    ) throws -> [NIFCollisionShape] {
        var reader = BinaryReader(block.data)
        reader.skip(16) // user data, padding, radius, padding
        let scale = try reader.readVector4().xyz
        reader.skip(20) // radius copy + scale copy
        let dataRef = try reader.readNIFRef()
        guard
            let (_, dataBlock) = try resolvedBlock(dataRef),
            dataBlock.typeName == "hkPackedNiTriStripsData"
        else {
            throw NIFError.malformed("packed strips data ref is missing or wrong type")
        }
        return try NIFCollisionTriangleCollections.decodePacked(
            data: dataBlock.data,
            scale: scale
        ).map {
            NIFCollisionShape(
                transform: parent,
                geometry: .triangleSoup(vertices: $0.vertices, indices: $0.indices),
                material: $0.material
            )
        }
    }

    private func decodeNiTriStripsShape(
        block: NIFBlock,
        parent: float4x4
    ) throws -> [NIFCollisionShape] {
        var reader = BinaryReader(block.data)
        let material = try reader.readUInt32()
        reader.skip(28) // radius, padding, grow-by
        let scale = try reader.readVector4().xyz
        let count = try Int(reader.readUInt32())
        guard count <= reader.bytesRemaining / 4 else {
            throw NIFError.malformed("NiTriStrips data count \(count) exceeds block size")
        }
        var shapes: [NIFCollisionShape] = []
        shapes.reserveCapacity(count)
        for _ in 0 ..< count {
            let dataRef = try reader.readNIFRef()
            guard
                let (_, dataBlock) = try resolvedBlock(dataRef),
                dataBlock.typeName == "NiTriStripsData"
            else {
                throw NIFError.malformed("NiTriStrips data ref is missing or wrong type")
            }
            let soup = try NIFCollisionTriangleCollections.decodeTriStrips(
                data: dataBlock.data,
                scale: scale
            )
            // The material lives on the shape rather than on the strips data:
            // NiTriStripsData's own material CRC names a render material, not a
            // Havok surface, so every strips block under one shape is the same
            // surface.
            shapes.append(NIFCollisionShape(
                transform: parent,
                geometry: .triangleSoup(vertices: soup.vertices, indices: soup.indices),
                material: material
            ))
        }
        return shapes
    }

    private func decodeConvexVertices(
        block: NIFBlock,
        parent: float4x4
    ) throws -> NIFCollisionShape {
        var reader = BinaryReader(block.data)
        let material = try reader.readUInt32()
        let radius = try reader.readFloat32() * NIFCollisionModel.havokToEngineScale
        reader.skip(24) // vertex and normal properties
        let count = try Int(reader.readUInt32())
        guard count <= reader.bytesRemaining / 16 else {
            throw NIFError.malformed("convex vertex count \(count) exceeds block size")
        }
        let scale = NIFCollisionModel.havokToEngineScale
        var vertices: [SIMD3<Float>] = []
        vertices.reserveCapacity(count)
        for _ in 0 ..< count {
            try vertices.append(reader.readVector4().xyz * scale)
        }
        let normalCount = try Int(reader.readUInt32())
        guard normalCount <= reader.bytesRemaining / 16 else {
            throw NIFError.malformed("convex normal count \(normalCount) exceeds block size")
        }
        var planes: [SIMD4<Float>] = []
        planes.reserveCapacity(normalCount)
        for _ in 0 ..< normalCount {
            var plane = try reader.readVector4()
            plane.w *= scale
            planes.append(plane)
        }
        let hull = NIFCollisionConvexHull.grown(vertices: vertices, planes: planes, radius: radius)
        return NIFCollisionShape(
            transform: parent,
            geometry: .convexVertices(vertices: hull.vertices, hullIndices: hull.indices),
            material: material,
            convexRadius: radius,
            storedPoints: vertices
        )
    }

    private func decodeBox(
        block: NIFBlock,
        parent: float4x4
    ) throws -> NIFCollisionShape {
        var reader = BinaryReader(block.data)
        let material = try reader.readUInt32()
        let scale = NIFCollisionModel.havokToEngineScale
        let radius = try max(0, reader.readFloat32() * scale)
        reader.skip(8) // padding
        // The convex radius is a shell outside the half extents.
        let halfExtents = try reader.readVector3() * scale + radius
        return NIFCollisionShape(
            transform: parent,
            geometry: .box(halfExtents: halfExtents),
            material: material,
            convexRadius: radius
        )
    }

    private func decodeSphere(
        block: NIFBlock,
        parent: float4x4
    ) throws -> NIFCollisionShape {
        var reader = BinaryReader(block.data)
        let material = try reader.readUInt32()
        let radius = try reader.readFloat32() * NIFCollisionModel.havokToEngineScale
        return NIFCollisionShape(
            transform: parent,
            geometry: .sphere(radius: radius),
            material: material
        )
    }

    private func decodeCapsule(
        block: NIFBlock,
        parent: float4x4
    ) throws -> NIFCollisionShape {
        var reader = BinaryReader(block.data)
        let material = try reader.readUInt32()
        reader.skip(12) // shell radius, padding
        let scale = NIFCollisionModel.havokToEngineScale
        let first = try reader.readVector3() * scale
        let radius1 = try reader.readFloat32() * scale
        let second = try reader.readVector3() * scale
        let radius2 = try reader.readFloat32() * scale
        return NIFCollisionShape(
            transform: parent,
            geometry: .capsule(
                first: first,
                second: second,
                radius: max(radius1, radius2)
            ),
            material: material
        )
    }
}
