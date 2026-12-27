// NiParticleSystem and BSStripParticleSystem (same layout). SSE (stream 100)
// and LE (stream 83) differ in the NiGeometry part: SSE has a bound, skin ref,
// and vertex desc. Layout: docs/skyrim/formats/nif-particles.md.

import Foundation
import OpenSkyFormatsCore
import simd

nonisolated struct NIFParticleSystem: Sendable {
    let object: NIFObjectPrefix
    /// NiPSysData block ref; -1 = none. Source differs by stream (see file
    /// header comment) but the resolved ref is the same either way.
    let dataRef: Int32
    let shaderPropertyRef: Int32
    let alphaPropertyRef: Int32
    /// The Far/Near values: far end, far start, near start, near end.
    let cameraFade: SIMD4<Float>
    /// nif.xml World Space (default true).
    let worldSpace: Bool
    /// NiPSysModifier block refs in chain order; -1 entries kept positional.
    let modifierRefs: [Int32]

    init(data: Data, header: NIFHeader) throws {
        var reader = BinaryReader(data)
        try self.init(reader: &reader, header: header)
    }

    init(reader: inout BinaryReader, header: NIFHeader) throws {
        let streamVersion = header.bsStream?.version ?? 0
        guard streamVersion == 83 || streamVersion == 100 else {
            throw NIFError.unsupported(
                "NiParticleSystem needs a Skyrim BS stream (83/100), got \(streamVersion)"
            )
        }
        object = try NIFObjectPrefix(reader: &reader, header: header)

        if streamVersion >= 100 {
            // NiGeometry (SSE / BSGeometry rows): bounding sphere, skin ref,
            // then shader + alpha refs. The NiPSysData ref comes later, inside
            // the NiParticleSystem fields.
            reader.skip(16) // NiBound: center (Vector3) + radius (float)
            reader.skip(4) // Skin ref, unused (skinned particles out of scope)
            shaderPropertyRef = try Int32(bitPattern: reader.readUInt32())
            alphaPropertyRef = try Int32(bitPattern: reader.readUInt32())
            reader.skip(8) // BSVertexDesc, unused by static decode
            cameraFade = try Self.readCameraFade(&reader)
            dataRef = try Int32(bitPattern: reader.readUInt32())
        } else {
            // NiGeometry (classic rows): data ref, skin instance, material
            // data, then shader + alpha refs. No inline vertex desc.
            dataRef = try Int32(bitPattern: reader.readUInt32())
            reader.skip(4) // Skin Instance ref, unused
            try Self.skipMaterialData(&reader)
            shaderPropertyRef = try Int32(bitPattern: reader.readUInt32())
            alphaPropertyRef = try Int32(bitPattern: reader.readUInt32())
            cameraFade = try Self.readCameraFade(&reader)
        }

        worldSpace = try reader.readUInt8() != 0
        modifierRefs = try reader.readNIFRefs(label: "modifier")
    }

    private static func readCameraFade(_ reader: inout BinaryReader) throws -> SIMD4<Float> {
        var values = SIMD4<Float>.zero
        for index in 0 ..< 4 {
            values[index] = try Float(reader.readUInt16())
        }
        return values
    }

    /// nif.xml MaterialData for version 20.2.0.7: material name/extra-data
    /// arrays framed by a count, an active-material index, then the
    /// needs-update flag. All ignored for static decode; only its length
    /// matters so the reader lands on the shader ref.
    private static func skipMaterialData(_ reader: inout BinaryReader) throws {
        let materialCount = try Int(reader.readUInt32())
        // Name (NiFixedString) + extra-data (int), 4 bytes each per material.
        guard materialCount >= 0, materialCount * 8 <= reader.bytesRemaining else {
            throw NIFError.malformed(
                "material count \(materialCount) exceeds block size"
            )
        }
        reader.skip(materialCount * 8)
        reader.skip(4) // Active Material index
        reader.skip(1) // Material Needs Update flag
    }
}
