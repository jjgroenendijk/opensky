// Shelf-packed r8 glyph atlas, rasterized with CoreGraphics; a white texel backs
// untextured quads. Smoothing is off, so renders are byte-deterministic. Cells keep
// their bytes so `releaseSWFGlyphs(where:)` can drop a movie and repack; that half lives
// in UIGlyphAtlasPacking.swift.

public import CoreGraphics
import CoreText
import simd

/// Cache key: glyph source namespace + font discriminator + glyph id + integer
/// pixel size. The namespace keeps SWF-font glyphs from colliding with system
/// glyphs that happen to share the same numeric `fontKey`.
nonisolated public struct UIGlyphKey: Hashable, Sendable {
    public enum Source: Hashable, Sendable {
        case system
        case swf
    }

    public let source: Source
    public let fontKey: Int
    public let glyphID: UInt16
    public let pixelSize: Int
    /// The turn and stretch of a glyph drawn at its own shape; zero for an upright picture.
    public var shape = SIMD4<Float>.zero
}

/// A packed glyph's atlas placement + placement metrics, all in pixels.
nonisolated public struct UIGlyphEntry: Equatable, Sendable {
    /// Atlas UV of the coverage cell (top-left, bottom-right), normalized.
    public let uvMin: SIMD2<Float>
    public let uvMax: SIMD2<Float>
    /// Coverage cell pixel size.
    public let size: SIMD2<Float>
    /// x: left side bearing; y: height of the cell above the baseline.
    public let bearing: SIMD2<Float>

    public static let empty = UIGlyphEntry(uvMin: .zero, uvMax: .zero, size: .zero, bearing: .zero)

    /// Whitespace / zero-area glyph -> emits no quad.
    public var isEmpty: Bool {
        size.x <= 0 || size.y <= 0
    }

    public init(
        uvMin: SIMD2<Float>,
        uvMax: SIMD2<Float>,
        size: SIMD2<Float>,
        bearing: SIMD2<Float>
    ) {
        self.uvMin = uvMin
        self.uvMax = uvMax
        self.size = size
        self.bearing = bearing
    }
}

nonisolated public final class UIGlyphAtlas {
    /// Every HUD and menu movie shares this atlas; 512 filled during the opening HUD hints.
    public static let dimension = 2048
    public static let padding = 1
    public static let whiteBlock = 4

    /// A cached glyph: its placement plus the coverage bytes that produced it.
    /// Coverage is retained so an eviction can repack the survivors without
    /// re-rasterizing them; empty (whitespace, unpackable) glyphs carry none.
    public struct PackedGlyph: Sendable {
        public let entry: UIGlyphEntry
        public let coverage: [UInt8]?

        public init(entry: UIGlyphEntry, coverage: [UInt8]?) {
            self.entry = entry
            self.coverage = coverage
        }

        public static let empty = PackedGlyph(entry: .empty, coverage: nil)
    }

    public let width = dimension
    public let height = dimension
    /// Coverage bytes, row-major, top-left origin (matches Metal texture v-down).
    /// Only the packing extension writes it.
    public private(set) var pixels: [UInt8]
    /// Bumped whenever the atlas image changes — new glyphs packed, or survivors
    /// repacked by an eviction -> the renderer re-uploads the texture.
    public var revision = 0
    /// UV of a fully-opaque texel; solid fills sample it for coverage == 1.
    public let whiteUV: SIMD2<Float>
    /// Glyphs dropped because the atlas was full, counted since the last
    /// eviction. Non-zero means text is missing from the rendered frame.
    public var packFailures = 0
    /// Atlas texels occupied by packed glyph cells (the white block excluded).
    var usedTexels = 0
    /// Shaped HUD text, kept across frames beside the glyphs it uses.
    let layouts = UITextLayoutCache()

    /// Internal, not private: the packing extension lives in another file so
    /// this type stays inside the strict-lint type-body limit.
    public var cache: [UIGlyphKey: PackedGlyph] = [:]
    var shelfX = 0
    public var shelfY: Int
    var shelfHeight = 0

    public init() {
        pixels = [UInt8](repeating: 0, count: Self.dimension * Self.dimension)
        whiteUV = SIMD2(
            Float(Self.whiteBlock) / 2 / Float(Self.dimension),
            Float(Self.whiteBlock) / 2 / Float(Self.dimension)
        )
        shelfY = Self.whiteBlock + Self.padding
        clearImage()
    }

    /// Glyph cells currently occupying the atlas (empty glyphs excluded).
    public var packedGlyphCount: Int {
        cache.values.count { $0.coverage != nil }
    }

    /// Occupied fraction of the atlas, 0...1, for diagnostics readouts.
    public var occupancy: Float {
        Float(usedTexels) / Float(width * height)
    }

    /// Returns the cached entry for a system-font glyph, rasterizing + packing
    /// on first use. `ctFont` must be built at `pixelSize` (same font `fontKey`
    /// identifies).
    func entry(
        fontKey: Int,
        glyphID: CGGlyph,
        pixelSize: Int,
        ctFont: CTFont
    ) -> UIGlyphEntry {
        let key = UIGlyphKey(
            source: .system, fontKey: fontKey, glyphID: UInt16(glyphID), pixelSize: pixelSize
        )
        if let cached = cache[key] {
            return cached.entry
        }
        var glyph = glyphID
        let bounds = unsafe CTFontGetBoundingRectsForGlyphs(ctFont, .default, &glyph, nil, 1)
        let failures = packFailures
        let packed = rasterize(bounds: bounds) { context, box in
            var mutableGlyph = glyph
            var position = CGPoint(x: Double(box.drawX), y: Double(box.drawY))
            unsafe CTFontDrawGlyphs(ctFont, &mutableGlyph, &position, 1, context)
        }
        remember(packed, for: key, failuresBefore: failures)
        return packed.entry
    }

    /// Returns the cached entry for an SWF-font glyph, rasterizing the supplied
    /// pixel-space CGPath (y-up, baseline at the origin) with an even-odd fill
    /// on first use. `makePath` runs only on a cache miss; nil (an empty glyph)
    /// caches as `.empty`. `fontKey` must be unique per (movie, font id) so two
    /// fonts' glyph indices never collide; the `.swf` namespace already
    /// separates these from system glyphs. `widening` pixels are added on each side.
    public func swfEntry(
        fontKey: Int,
        glyphIndex: Int,
        emPixelSize: Int,
        look: (shape: SIMD4<Float>, widening: Float) = (.zero, 0),
        makePath: () -> CGPath?
    ) -> UIGlyphEntry {
        let key = UIGlyphKey(
            source: .swf, fontKey: fontKey,
            glyphID: UInt16(truncatingIfNeeded: glyphIndex), pixelSize: emPixelSize,
            shape: look.shape
        )
        if let cached = cache[key] {
            return cached.entry
        }
        let failures = packFailures
        let packed: PackedGlyph = if let path = makePath() {
            rasterize(bounds: path.boundingBoxOfPath, widening: look.widening) { context, box in
                context.translateBy(x: CGFloat(box.drawX), y: CGFloat(box.drawY))
                context.addPath(path)
                context.drawPath(using: .eoFill)
            }
        } else {
            .empty
        }
        remember(packed, for: key, failuresBefore: failures)
        return packed.entry
    }

    /// A glyph that did not fit is not cached, so it packs once an eviction frees room.
    private func remember(_ packed: PackedGlyph, for key: UIGlyphKey, failuresBefore: Int) {
        if packFailures == failuresBefore {
            cache[key] = packed
        }
    }

    /// Clears the image to its initial state: everything transparent except the
    /// reserved solid-white block top-left that backs untextured quads.
    public func clearImage() {
        for index in pixels.indices {
            pixels[index] = 0
        }
        for row in 0 ..< Self.whiteBlock {
            for col in 0 ..< Self.whiteBlock {
                pixels[row * Self.dimension + col] = 255
            }
        }
    }

    /// Writes one packed cell's coverage into the atlas image.
    func blit(
        coverage: [UInt8],
        cell: (width: Int, height: Int),
        origin: (x: Int, y: Int)
    ) {
        let (cellWidth, cellHeight) = cell
        let (originX, originY) = origin
        for row in 0 ..< cellHeight {
            let destRow = (originY + row) * width + originX
            for col in 0 ..< cellWidth {
                pixels[destRow + col] = coverage[row * cellWidth + col]
            }
        }
    }
}
