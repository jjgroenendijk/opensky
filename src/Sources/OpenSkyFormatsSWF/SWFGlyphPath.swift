// Converts a decoded glyph into a CGPath for the UI glyph atlas. Glyphs use
// straight and quadratic edges and fill even-odd. Spec: SWF v19 chapters 6 and
// 10. See docs/skyrim/formats/swf-text.md and docs/opensky/ui/screen-space-layer.md.

public import CoreGraphics

nonisolated public enum SWFGlyphPath: Sendable {
    /// A CGPath for a glyph, scaled so one EM spans `emPixelSize` pixels and
    /// flipped to y-up with the baseline at 0. `unitsPerEM` is 1024 for
    /// DefineFont2 and 20480 for DefineFont3. `slant` moves a point sideways by that part of
    /// its height. `shape` then turns the outline, in y-down pixels. Nil for an empty glyph.
    public static func makePath(
        segments: [SWFShapeSegment],
        unitsPerEM: Int,
        emPixelSize: Int,
        slant: Float = 0,
        shape: SWFTransform = .identity
    ) -> CGPath? {
        guard !segments.isEmpty, unitsPerEM > 0, emPixelSize > 0 else { return nil }
        let scale = Float(emPixelSize) / Float(unitsPerEM)
        let point = { (x: Int32, y: Int32) in
            let upright = SIMD2(Float(x) - Float(y) * slant, Float(y)) * scale
            let place = shape.apply(upright)
            return CGPoint(x: CGFloat(place.x), y: CGFloat(-place.y))
        }
        let path = CGMutablePath()
        // NaN start guarantees the first segment opens a new contour, and any
        // move-to (a glyph's fromPoint jumping off the previous end) starts one.
        var pen = CGPoint(x: CGFloat.nan, y: CGFloat.nan)
        for segment in segments {
            let from = point(segment.fromX, segment.fromY)
            if from != pen {
                path.move(to: from)
            }
            switch segment.edge {
            case let .line(toX, toY):
                let end = point(toX, toY)
                path.addLine(to: end)
                pen = end
            case let .quadratic(controlX, controlY, toX, toY):
                let control = point(controlX, controlY)
                let end = point(toX, toY)
                path.addQuadCurve(to: end, control: control)
                pen = end
            }
        }
        return path.isEmpty ? nil : path
    }
}
