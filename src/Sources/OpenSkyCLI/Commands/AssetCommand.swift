// `nif <key>` / `dds <key>`: fetch one asset through the VFS and dump what
// the engine parsers see — NIF container stats + flattened model summary,
// DDS header + mip chain. Same code paths the renderer uses, so a parse
// failure here reproduces a renderer skip exactly.

import Foundation
import OpenSkyCLIArguments
import OpenSkyFormatsCore
import OpenSkyFormatsMesh
import OpenSkyGameData
import OpenSkyPreview
import simd

enum AssetCommand {
    static func runNIF(context: CLIContext, arguments: NIFArguments) throws {
        let key = arguments.asset.path
        let file: NIFFile
        do {
            file = try NIFFile(data: context.makeFileSystem().contents(forPath: key))
        } catch {
            throw CLIError.failure("cannot parse \(key): \(String(describing: error))")
        }

        let header = file.header
        print(
            "[INFO] \(header.versionLine), user version \(header.userVersion), "
                + "BS stream \(header.bsStream.map { String($0.version) } ?? "-")"
        )
        let counts = file.blockTypeCounts().sorted { ($0.value, $1.key) > ($1.value, $0.key) }
        print(
            "blocks: \(file.blocks.count) — "
                + counts.map { "\($0.key) \($0.value)" }.joined(separator: ", ")
        )
        for (index, block) in file.blocks.enumerated() {
            if let node = decodedNode(index, block, header: file.header) {
                let offset = node.object.translation
                print(
                    "block \(index): \(block.typeName) \(node.object.name ?? "-") "
                        + "at (\(offset.x), \(offset.y), \(offset.z)) children \(node.children)"
                )
            } else if let shape = decodedShape(index, block, file: file) {
                print(
                    "block \(index): \(block.typeName) \(shape.object.name ?? "-") "
                        + "\(shape.positions.count) vertices, \(shape.indices.count / 3) triangles"
                        + NIFTangentReport.summary(of: shape)
                )
            }
        }
        printModelSummary(file: file)
        for extra in NIFStringExtraData.all(in: file) {
            print("string extra data: \(extra.name ?? "-") = \(extra.value ?? "-")")
        }
        for (index, marker) in NIFFurnitureMarker.markers(in: file).enumerated() {
            let offset = marker.offset
            print(
                "furniture marker \(index): at (\(offset.x), \(offset.y), \(offset.z)) "
                    + "heading \(marker.heading) type \(marker.animationType) "
                    + "entry \(marker.entryPoints)"
            )
        }
        if arguments.sequences {
            NIFSequenceReport.print(file: file)
            NIFParticleReport.print(file: file)
        }
        if arguments.controllers {
            NIFControllerReport.print(file: file)
        }
        if arguments.physics {
            let model = file.collisionModel()
            model.physicsReport.forEach { print($0) }
            for failure in model.decodeFailures {
                print("[WARNING] collision block \(failure.block): \(failure.message)")
            }
        }
    }

    private static func decodedNode(
        _ index: Int,
        _ block: NIFBlock,
        header: NIFHeader
    ) -> NIFNode? {
        guard NIFNode.traversedTypes.contains(block.typeName) else { return nil }
        return decodedOrWarn(index, block) { try NIFNode(data: block.data, header: header) }
    }

    private static func decodedShape(
        _ index: Int,
        _ block: NIFBlock,
        file: NIFFile
    ) -> NIFTriShape? {
        decodedOrWarn(index, block) { try file.triShape(of: block) }.flatMap(\.self)
    }

    private static func decodedOrWarn<Value>(
        _ index: Int,
        _ block: NIFBlock,
        _ decode: () throws -> Value
    ) -> Value? {
        do {
            return try decode()
        } catch {
            printError("[WARNING] block \(index) \(block.typeName) failed to decode: \(error)")
            return nil
        }
    }

    /// Flattened engine-model view (drawable meshes + resolved materials).
    private static func printModelSummary(file: NIFFile) {
        let model: Model
        do {
            model = try file.model()
        } catch {
            printError("[WARNING] scene graph flatten failed: \(String(describing: error))")
            return
        }
        let vertexCount = model.meshes.reduce(0) { $0 + $1.positions.count }
        let triangleCount = model.meshes.reduce(0) { $0 + $1.indices.count / 3 }
        print(
            "model: \(model.meshes.count) drawable meshes "
                + "(\(model.skippedShapeCount) skipped), \(vertexCount) vertices, "
                + "\(triangleCount) triangles"
        )
        if let bounds = ModelBounds.containing(model: model) {
            print(
                "bounds: min (\(bounds.min.x), \(bounds.min.y), \(bounds.min.z)) "
                    + "max (\(bounds.max.x), \(bounds.max.y), \(bounds.max.z))"
            )
        }
        for (index, material) in model.materials.enumerated() {
            print(
                "material \(index): diffuse \(material.diffuseTexture ?? "-"), "
                    + "normal \(material.normalTexture ?? "-")"
                    + (material.alphaTestThreshold != nil ? ", alpha-test" : "")
                    + (material.doubleSided ? ", double-sided" : "")
                    + (material.additiveBlend != nil ? ", additive" : "")
                    + (material.effect.map(effectDescription) ?? "")
            )
        }
        for mesh in model.meshes {
            guard let parts = mesh.skinning?.bodyParts, !parts.isEmpty else { continue }
            print("body parts \(mesh.name ?? "-"): " + parts.map {
                "\($0.bodyPart) (\($0.indices.count / 3) triangles)"
            }.joined(separator: ", "))
        }
        for mesh in model.meshes {
            guard let segment = mesh.objectLODSegment else { continue }
            let cells = mesh.positions.map { position in
                let moved = mesh.transform * SIMD4(position, 1)
                return SIMD2(moved.x, moved.y) / 4096
            }
            let low = cells.reduce(SIMD2(repeating: Float.infinity)) { simd_min($0, $1) }
            let high = cells.reduce(SIMD2(repeating: -Float.infinity)) { simd_max($0, $1) }
            print(
                "LOD segment \(segment) \(mesh.name ?? "-"): \(mesh.indices.count / 3) "
                    + "triangles, cells x \(low.x)...\(high.x), y \(low.y)...\(high.y)"
            )
        }
    }

    /// The effect shading a shape draws with, so an effect mesh's look can be checked.
    private static func effectDescription(_ effect: EffectShading) -> String {
        let color = effect.baseColor
        return ", effect colour (\(color.x), \(color.y), \(color.z), \(color.w)) "
            + "x \(effect.baseColorScale), palette \(effect.paletteTexture ?? "-")"
            + (effect.paletteColor ? " colour" : "") + (effect.paletteAlpha ? " alpha" : "")
            + (effect.vertexColors ? ", vertex colours" : "")
            + (effect.vertexAlpha ? ", vertex alpha" : "")
            + (effect.falloff != nil ? ", falloff" : "")
    }

    static func runDDS(context: CLIContext, arguments: DDSArguments) throws {
        let key = arguments.asset.path
        let data: Data
        let file: DDSFile
        do {
            data = try context.makeFileSystem().contents(forPath: key)
            file = try DDSFile(data: data, allowsVolume: true)
        } catch {
            throw CLIError.failure("cannot parse \(key): \(String(describing: error))")
        }
        print("[INFO] " + AssetInfoText.dds(file: file, byteCount: data.count))
        if let out = arguments.out {
            try writeUploadedDDS(context: context, arguments: arguments, file: file, out: out)
        }
    }
}
