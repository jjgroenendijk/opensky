// NiAlphaProperty: packed blend and test bits plus a byte threshold. Cutouts
// such as foliage use the test bit; translucency uses the blend bit.
// Bit layout and sources: docs/skyrim/formats/nif-materials.md.

import Foundation
import OpenSkyFormatsCore

nonisolated public struct NIFAlphaProperty: Equatable, Sendable {
    let name: String?
    /// Raw AlphaFlags; derived accessors below.
    let flags: UInt16
    /// Alpha-test cutoff, 0-255.
    let threshold: UInt8

    public var blendEnabled: Bool {
        flags & 0x0001 != 0
    }

    /// nif.xml AlphaFunction: 0 ONE, 1 ZERO, 4 DEST_COLOR, 5 INV_DEST_COLOR,
    /// 6 SRC_ALPHA, 7 INV_SRC_ALPHA…
    public var sourceBlendMode: UInt16 {
        (flags >> 1) & 0xF
    }

    public var destinationBlendMode: UInt16 {
        (flags >> 5) & 0xF
    }

    /// Blend with destination factor ONE: the shape only adds light.
    var isAdditive: Bool {
        blendEnabled && destinationBlendMode == 0
    }

    /// The additive blend, nil when the shape does not add light. Source ONE (0) adds
    /// the colour as it is; every other source factor is read as SRC_ALPHA.
    var additiveBlend: AdditiveBlend? {
        guard isAdditive else { return nil }
        return sourceBlendMode == 0 ? .one : .sourceAlpha
    }

    var testEnabled: Bool {
        flags & 0x0200 != 0
    }

    /// nif.xml TestFunction: 0 ALWAYS … 4 GREATER (default) … 7 NEVER.
    var testFunction: UInt16 {
        (flags >> 10) & 0x7
    }

    /// A placed reference's alpha cutoff may replace `threshold`
    /// (docs/skyrim/formats/placed-references.md#how-the-game-uses-the-reference-extras).
    var takesPlacedCutoff: Bool {
        flags & 0x8000 != 0
    }

    var noSorter: Bool {
        flags & 0x2000 != 0
    }

    /// Threshold remapped for shader compare against sampled alpha.
    var testThreshold: Float {
        Float(threshold) / 255
    }

    init(data: Data, header: NIFHeader) throws {
        var reader = BinaryReader(data)
        name = try NIFObjectNET(reader: &reader, header: header).name
        flags = try reader.readUInt16()
        threshold = try reader.readUInt8()
    }
}
