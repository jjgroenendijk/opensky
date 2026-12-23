// Rasterization, shelf packing and eviction for `UIGlyphAtlas`. The atlas is one
// fixed texture for all movies, so swapping movies would fill it; releasing a movie
// repacks the survivors from their kept bytes.

public import CoreGraphics
import simd

nonisolated extension UIGlyphAtlas {
    /// A glyph's tight coverage cell: pixel size + the draw origin (offset that
    /// shifts the baseline-relative bbox into the cell) + the left/top bearings.
    public struct GlyphBox: Sendable {
        public let width: Int
        public let height: Int
        public let drawX: Int
        public let drawY: Int
        public let bearingX: Int
        public let bearingY: Int
    }

    /// Drops SWF glyphs whose `fontKey` is released and repacks the rest; system-font
    /// glyphs stay. Returns the dropped count. Survivors move, so do not hold
    /// `UIGlyphEntry` values across the call; `revision` triggers a re-upload.
    @discardableResult
    public func releaseSWFGlyphs(where isReleased: (Int) -> Bool) -> Int {
        let released = cache.filter { key, _ in
            key.source == .swf && isReleased(key.fontKey)
        }
        guard !released.isEmpty else { return 0 }
        let droppedCells = released.values.count { $0.coverage != nil }
        for key in released.keys {
            cache.removeValue(forKey: key)
        }
        repackSurvivors()
        return droppedCells
    }

    /// Rebuilds the atlas image from the surviving cache entries, tallest cell
    /// first so the shelves stay tight. Deterministic: the survivor order is a
    /// total order over the keys, so the same survivor set always produces the
    /// same image. A survivor that somehow fails to repack is evicted rather
    /// than left pointing at a stale cell.
    private func repackSurvivors() {
        let survivors = cache
            .filter { $0.value.coverage != nil }
            .sorted { Self.packsBefore($0, $1) }
        clearImage()
        shelfX = 0
        shelfY = Self.whiteBlock + Self.padding
        shelfHeight = 0
        usedTexels = 0
        packFailures = 0
        for (key, glyph) in survivors {
            guard let coverage = glyph.coverage else { continue }
            let cellWidth = Int(glyph.entry.size.x)
            let cellHeight = Int(glyph.entry.size.y)
            guard
                let placement = pack(
                    cellWidth: cellWidth, cellHeight: cellHeight, coverage: coverage
                )
            else {
                cache.removeValue(forKey: key)
                continue
            }
            cache[key] = PackedGlyph(
                entry: UIGlyphEntry(
                    uvMin: uv(x: placement.x, y: placement.y),
                    uvMax: uv(x: placement.x + cellWidth, y: placement.y + cellHeight),
                    size: glyph.entry.size,
                    bearing: glyph.entry.bearing
                ),
                coverage: coverage
            )
        }
        revision += 1
    }

    /// Repack order: tallest cell first, ties broken by a total order over the
    /// key fields so repacking never depends on dictionary iteration order.
    private static func packsBefore(
        _ lhs: (key: UIGlyphKey, value: PackedGlyph),
        _ rhs: (key: UIGlyphKey, value: PackedGlyph)
    ) -> Bool {
        if lhs.value.entry.size.y != rhs.value.entry.size.y {
            return lhs.value.entry.size.y > rhs.value.entry.size.y
        }
        if lhs.key.fontKey != rhs.key.fontKey {
            return lhs.key.fontKey < rhs.key.fontKey
        }
        if lhs.key.glyphID != rhs.key.glyphID {
            return lhs.key.glyphID < rhs.key.glyphID
        }
        if lhs.key.pixelSize != rhs.key.pixelSize {
            return lhs.key.pixelSize < rhs.key.pixelSize
        }
        return lhs.key.source == .system && rhs.key.source == .swf
    }

    private func uv(x: Int, y: Int) -> SIMD2<Float> {
        SIMD2(Float(x) / Float(width), Float(y) / Float(height))
    }

    /// Shared rasterization: fit a tight cell to `bounds`, run `draw` into a
    /// grayscale context, and shelf-pack the coverage. `draw` positions its
    /// content using the box's draw origin (system glyphs via the draw
    /// position, SWF paths via a context translate). `widening` spreads the coverage by
    /// that many pixels to each side, for a made bold.
    public func rasterize(
        bounds: CGRect,
        widening: Float = 0,
        draw: (CGContext, GlyphBox) -> Void
    ) -> PackedGlyph {
        guard
            let box = glyphBox(from: bounds.insetBy(dx: -CGFloat(widening), dy: 0)),
            let drawn = renderCoverage(box: box, draw: draw)
        else { return .empty }
        let coverage = widening > 0
            ? Self.widened(drawn, rowLength: box.width, by: widening) : drawn
        guard
            let placement = pack(cellWidth: box.width, cellHeight: box.height, coverage: coverage)
        else {
            packFailures += 1
            return .empty
        }
        return PackedGlyph(
            entry: UIGlyphEntry(
                uvMin: uv(x: placement.x, y: placement.y),
                uvMax: uv(x: placement.x + box.width, y: placement.y + box.height),
                size: SIMD2(Float(box.width), Float(box.height)),
                bearing: SIMD2(Float(box.bearingX), Float(box.bearingY))
            ),
            coverage: coverage
        )
    }

    /// Each texel takes the largest coverage up to `reach` pixels to its left and right, so
    /// an outline moves sideways and keeps its height.
    static func widened(_ coverage: [UInt8], rowLength: Int, by reach: Float) -> [UInt8] {
        let whole = Int(reach)
        let part = reach - Float(whole)
        return coverage.indices.map { index in
            let column = index % rowLength
            let rowStart = index - column
            let value = { (offset: Int) -> Float in
                let place = column + offset
                return place >= 0 && place < rowLength ? Float(coverage[rowStart + place]) : 0
            }
            var largest = (-whole ... whole).map(value).max() ?? 0
            for side in [-1, 1] {
                let near = value(side * whole), far = value(side * (whole + 1))
                largest = max(largest, near + (far - near) * part)
            }
            return UInt8(largest.rounded())
        }
    }

    /// A padded integer cell around a baseline-relative bounding box. `maxY` is
    /// the cell top's height above the baseline (CG y-up). nil for an empty box.
    private func glyphBox(from bounds: CGRect) -> GlyphBox? {
        guard bounds.width > 0, bounds.height > 0, !bounds.isNull, !bounds.isInfinite else {
            return nil
        }
        let minX = Int(bounds.minX.rounded(.down)) - Self.padding
        let minY = Int(bounds.minY.rounded(.down)) - Self.padding
        let maxX = Int(bounds.maxX.rounded(.up)) + Self.padding
        let maxY = Int(bounds.maxY.rounded(.up)) + Self.padding
        let box = GlyphBox(
            width: maxX - minX, height: maxY - minY,
            drawX: -minX, drawY: -minY, bearingX: minX, bearingY: maxY
        )
        guard box.width > 0, box.height > 0 else { return nil }
        return box
    }

    /// Draws white-on-black into a tight grayscale bitmap, returning its
    /// coverage bytes (top-left origin). Font smoothing off for determinism.
    private func renderCoverage(box: GlyphBox, draw: (CGContext, GlyphBox) -> Void) -> [UInt8]? {
        guard
            let context = unsafe CGContext(
                data: nil,
                width: box.width,
                height: box.height,
                bitsPerComponent: 8,
                bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceGray(),
                bitmapInfo: CGImageAlphaInfo.none.rawValue
            ) else { return nil }
        context.setShouldAntialias(true)
        context.setShouldSmoothFonts(false)
        context.setAllowsFontSmoothing(false)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        draw(context, box)
        guard let data = unsafe context.data else { return nil }
        let bytesPerRow = context.bytesPerRow
        var coverage = [UInt8](repeating: 0, count: box.width * box.height)
        // CG bitmap memory row 0 is the image top -> copy directly, no flip.
        for row in 0 ..< box.height {
            let source = unsafe data.advanced(by: row * bytesPerRow)
                .assumingMemoryBound(to: UInt8.self)
            for col in 0 ..< box.width {
                coverage[row * box.width + col] = unsafe source[col]
            }
        }
        return coverage
    }

    /// Shelf-packs a cell, blitting its coverage into the atlas. nil when the
    /// atlas is full (glyph dropped rather than overrunning).
    private func pack(cellWidth: Int, cellHeight: Int, coverage: [UInt8]) -> (x: Int, y: Int)? {
        if shelfX + cellWidth > width {
            shelfY += shelfHeight + Self.padding
            shelfX = 0
            shelfHeight = 0
        }
        guard shelfX + cellWidth <= width, shelfY + cellHeight <= height else {
            return nil
        }
        let originX = shelfX
        let originY = shelfY
        blit(
            coverage: coverage, cell: (cellWidth, cellHeight), origin: (originX, originY)
        )
        shelfX += cellWidth + Self.padding
        shelfHeight = max(shelfHeight, cellHeight)
        usedTexels += cellWidth * cellHeight
        revision += 1
        return (originX, originY)
    }
}
