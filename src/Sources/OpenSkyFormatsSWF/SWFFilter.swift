// PlaceObject3 FILTERLIST: the filters the game draws keep their values; the other kinds keep
// only their FilterID. Layout: docs/skyrim/formats/swf-display-list.md#filters.

import Foundation

/// A drop shadow or a glow. A glow is a shadow with no distance.
nonisolated public struct SWFShadowFilter: Equatable, Sendable {
    public var color: SWFColor
    /// Blur radii and distance in pixels; angle in radians, 0 along +x, turning to +y.
    public var blurX: Float = 0
    public var blurY: Float = 0
    public var angle: Float = 0
    public var distance: Float = 0
    public var strength: Float = 1
    public var isInner = false
    public var isKnockout = false
    /// False hides the object itself, so only its shadow draws.
    public var drawsSource = true
    public var isGlow = false
    public var passes = 1

    public init(color: SWFColor) {
        self.color = color
    }
}

nonisolated public struct SWFBlurFilter: Equatable, Sendable {
    public var x: Float
    public var y: Float
    public var passes = 1

    public init(x: Float, y: Float, passes: Int = 1) {
        self.x = x
        self.y = y
        self.passes = passes
    }

    /// The game draws a blur only when one axis is above 1 pixel.
    var isDrawn: Bool {
        max(x, y) > 1
    }
}

/// A bevel: a highlight on one side of the object's edge, and a shadow on the other.
nonisolated public struct SWFBevelFilter: Equatable, Sendable {
    /// The game draws `full`, which only a script can set, as `outer`.
    public enum Side: Equatable, Sendable {
        case inner, outer, full
    }

    /// The shadow colour, the blur, and the offset. Its `isInner` is not used.
    public var shadow: SWFShadowFilter
    public var highlight: SWFColor
    public var side = Side.inner

    public init(shadow: SWFShadowFilter, highlight: SWFColor) {
        self.shadow = shadow
        self.highlight = highlight
    }
}

nonisolated public enum SWFFilter: Equatable, Sendable {
    case shadow(SWFShadowFilter)
    case blur(SWFBlurFilter)
    case bevel(SWFBevelFilter)
    /// Four rows of five: the parts of red, green, blue, and alpha, then a part to add,
    /// 0 to 255.
    case colorMatrix([Float])
    /// A kind the game does not draw, by its FilterID.
    case other(id: UInt8)

    static let dropShadowID: UInt8 = 0
    static let blurID: UInt8 = 1
    static let glowID: UInt8 = 2
    static let bevelID: UInt8 = 3
    static let colorMatrixID: UInt8 = 6
    /// An object keeps at most this many filters.
    static let limit = 4
    public static let colorMatrixCount = 20

    /// The FilterID the tag stored.
    public var id: UInt8 {
        switch self {
        case let .shadow(shadow): shadow.isGlow ? Self.glowID : Self.dropShadowID
        case .blur: Self.blurID
        case .bevel: Self.bevelID
        case .colorMatrix: Self.colorMatrixID
        case let .other(id): id
        }
    }

    /// Reads a FILTERLIST (spec PlaceObject3, pp. 40-48).
    static func parseList(_ bits: inout SWFBitReader) throws -> [SWFFilter] {
        let count = try Int(bits.readAlignedUInt8())
        return try (0 ..< count).map { _ in try parse(&bits) }
    }

    private static func parse(_ bits: inout SWFBitReader) throws -> SWFFilter {
        let filterID = try bits.readAlignedUInt8()
        switch filterID {
        case dropShadowID:
            var shadow = try SWFShadowFilter(color: SWFShapeParser.parseColor(
                &bits,
                hasAlpha: true
            ))
            shadow.blurX = try fixed(&bits)
            shadow.blurY = try fixed(&bits)
            shadow.angle = try fixed(&bits)
            shadow.distance = try fixed(&bits)
            try readStrengthAndFlags(into: &shadow, &bits)
            return .shadow(shadow)
        case blurID:
            let blurX = try fixed(&bits), blurY = try fixed(&bits)
            // Passes UB[5], Reserved UB[3]
            let passes = try Int(bits.readAlignedUInt8() >> 3)
            return .blur(SWFBlurFilter(x: blurX, y: blurY, passes: drawnPasses(passes)))
        case glowID:
            var glow = try SWFShadowFilter(color: SWFShapeParser.parseColor(&bits, hasAlpha: true))
            glow.blurX = try fixed(&bits)
            glow.blurY = try fixed(&bits)
            glow.isGlow = true
            try readStrengthAndFlags(into: &glow, &bits)
            return .shadow(glow)
        case bevelID:
            return try .bevel(parseBevel(&bits))
        case colorMatrixID:
            return try .colorMatrix((0 ..< colorMatrixCount).map { _ in
                let low = try UInt32(bits.readAlignedUInt16())
                return try Float(bitPattern: UInt32(bits.readAlignedUInt16()) << 16 | low)
            })
        default:
            try skip(filterID, &bits)
            return .other(id: filterID)
        }
    }

    /// The passes run from 1 to 15, and 0 counts as 1.
    static func drawnPasses(_ passes: Int) -> Int {
        min(max(passes, 1), 15)
    }

    private static func parseBevel(_ bits: inout SWFBitReader) throws -> SWFBevelFilter {
        let highlight = try SWFShapeParser.parseColor(&bits, hasAlpha: true)
        var shadow = try SWFShadowFilter(
            color: SWFShapeParser.parseColor(&bits, hasAlpha: true)
        )
        shadow.blurX = try fixed(&bits)
        shadow.blurY = try fixed(&bits)
        shadow.angle = try fixed(&bits)
        shadow.distance = try fixed(&bits)
        shadow.strength = try Float(Int16(bitPattern: bits.readAlignedUInt16())) / 256
        let flags = try bits.readAlignedUInt8()
        shadow.isKnockout = flags & 0x40 != 0
        shadow.drawsSource = flags & 0x20 != 0
        shadow.passes = drawnPasses(Int(flags & 0x0F))
        var bevel = SWFBevelFilter(shadow: shadow, highlight: highlight)
        bevel.side = flags & 0x80 != 0 ? .inner : .outer
        return bevel
    }

    /// The strength and the flag byte both shadow kinds end with.
    private static func readStrengthAndFlags(
        into shadow: inout SWFShadowFilter, _ bits: inout SWFBitReader
    ) throws {
        shadow.strength = try Float(Int16(bitPattern: bits.readAlignedUInt16())) / 256
        let flags = try bits.readAlignedUInt8()
        shadow.isInner = flags & 0x80 != 0
        shadow.isKnockout = flags & 0x40 != 0
        shadow.drawsSource = flags & 0x20 != 0
        shadow.passes = drawnPasses(Int(flags & 0x1F))
    }

    /// FIXED: a signed 16.16 number, low half first.
    private static func fixed(_ bits: inout SWFBitReader) throws -> Float {
        let low = try UInt32(bits.readAlignedUInt16())
        let high = try UInt32(bits.readAlignedUInt16())
        return Float(Int32(bitPattern: high << 16 | low)) / 65536
    }

    private static func skip(_ filterID: UInt8, _ bits: inout SWFBitReader) throws {
        let size: Int
        switch filterID {
        case 4, 7: // GradientGlow and GradientBevel: NumColors, then 5 bytes a colour
            size = try Int(bits.readAlignedUInt8()) * 5 + 19
        case 5: // Convolution: MatrixX, MatrixY, then a FLOAT each, then a fixed tail
            let matrixX = try Int(bits.readAlignedUInt8())
            let matrixY = try Int(bits.readAlignedUInt8())
            size = 4 + 4 + matrixX * matrixY * 4 + 4 + 1
        default: throw SWFDisplayListError.unknownFilterID(filterID)
        }
        bits.align()
        guard bits.remainingData.count >= size else {
            throw SWFBitReaderError.outOfBounds(
                bitsRequested: size * 8, bitsRemaining: bits.remainingData.count * 8
            )
        }
        bits.advance(byteCount: size)
    }
}
