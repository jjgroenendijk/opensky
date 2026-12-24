// The filtered and blended parts of a movie. Each layer draws on its own first, into a box of
// a shared texture. A second draw then filters that picture and mixes it into the one around
// it. See docs/opensky/ui/swf-layer.md#filters-and-blend-modes.

import OpenSkyFormatsSWF
import OpenSkyRenderCore
import OpenSkyShaderTypes
import simd

/// A layer the walk has not left yet.
nonisolated struct SWFOpenLayer {
    let layer: SWFSceneLayer
    var ops: [SWFDrawOp] = []
    /// The screen pixels its draws cover so far.
    var box: SWFPixelBox?
}

/// A finished layer: what draws into its box, and the first half of its blur.
nonisolated struct SWFLayerDraw {
    /// How many layers lie around it. The deepest layers draw first.
    let depth: Int
    let content: SWFLayerTextures.Content
    let ops: [SWFDrawOp]
    let blur: SWFDrawOp?
    /// Its box in the layer textures, in pixels.
    let origin: SIMD2<Int>
    let size: SIMD2<Int>
}

/// One filter in screen pixels.
nonisolated struct SWFPixelFilter {
    var kind = SWFLayerKind.plain
    var kernelX = SWFBoxKernel(width: 1, passes: 1)
    var kernelY = SWFBoxKernel(width: 1, passes: 1)
    var offset = SIMD2<Float>.zero

    /// `scale` is the size of a stage pixel on the screen.
    init(_ filter: SWFFilter?, scale: SIMD2<Float>) {
        switch filter {
        case let .shadow(shadow):
            kind = .shadow
            blur(SIMD2(shadow.blurX, shadow.blurY) * scale, passes: shadow.passes)
            offset = Self.offset(of: shadow) * scale
        case let .bevel(bevel):
            kind = .bevel
            blur(
                SIMD2(bevel.shadow.blurX, bevel.shadow.blurY) * scale,
                passes: bevel.shadow.passes
            )
            offset = Self.offset(of: bevel.shadow) * scale
        case let .blur(size):
            kind = .blur
            blur(SIMD2(size.x, size.y) * scale, passes: size.passes)
        case .colorMatrix:
            kind = .colorMatrix
        case .other, nil:
            break
        }
    }

    /// How far the filter draws outside the object, in pixels.
    var margin: Float {
        let reach = SIMD2(kernelX.reach, kernelY.reach) + simd_abs(offset)
        return reach.max().rounded(.up) + 1
    }

    var isBlurred: Bool {
        kind == .shadow || kind == .bevel || kind == .blur
    }

    private mutating func blur(_ size: SIMD2<Float>, passes: Int) {
        kernelX = SWFBoxKernel(width: size.x, passes: passes)
        kernelY = SWFBoxKernel(width: size.y, passes: passes)
    }

    private static func offset(of shadow: SWFShadowFilter) -> SIMD2<Float> {
        SIMD2(cos(shadow.angle), sin(shadow.angle)) * shadow.distance
    }
}

nonisolated extension SWFFrameBuilder {
    /// Ring slots one layer takes at most.
    static let layerDraws = 2
    static let layerQuads = 2 * kernelQuads
    private static let kernelQuads = 3
    private static let twipsPerPixel: Float = 20

    /// Adds a draw to the innermost open layer, or to the picture itself.
    mutating func append(_ op: SWFDrawOp) {
        if
            case let .content(_, blend) = op.kind,
            case var .draw(draw) = uniforms[op.uniformIndex]
        {
            draw.blendMode = blend.rawValue
            uniforms[op.uniformIndex] = .draw(draw)
        }
        if openLayers.isEmpty {
            ops.append(op)
        } else {
            openLayers[openLayers.count - 1].ops.append(op)
        }
    }

    mutating func appendGlyphQuad(_ vertices: [SWFVertex]) {
        glyphVertices.append(contentsOf: vertices)
        guard !openLayers.isEmpty else { return }
        cover(SWFPixelBox.around(vertices.map(\.position)))
    }

    /// Counts a shape's bounds, in its own twips, to the open layer.
    mutating func grow(by bounds: SWFPixelBox?, through toPixels: SWFTransform) {
        guard !openLayers.isEmpty, let bounds else { return }
        let corners = [
            bounds.low, bounds.high, SIMD2(bounds.low.x, bounds.high.y),
            SIMD2(bounds.high.x, bounds.low.y)
        ]
        cover(SWFPixelBox.around(corners.map(toPixels.apply)))
    }

    private mutating func cover(_ box: SWFPixelBox?) {
        guard let box, box.low.x.isFinite, box.low.y.isFinite else { return }
        openLayers[openLayers.count - 1].box = box.union(openLayers[openLayers.count - 1].box)
    }

    /// Gives the innermost layer its box and puts its mix into the picture around it.
    mutating func closeLayer() {
        guard let open = openLayers.popLast(), let box = open.box else { return }
        let scale = simd_abs(SIMD2(stageToPixels.scaleX, stageToPixels.scaleY))
            * Self.twipsPerPixel
        let filter = SWFPixelFilter(open.layer.filter, scale: scale)
        guard let area = box.pixels(margin: filter.margin, view: viewport) else { return }
        let size = SIMD2<Int>(area.high - area.low)
        guard
            uniforms.count + Self.layerDraws <= movie.drawCapacity,
            glyphVertices.count / 6 + Self.layerQuads <= movie.glyphQuadCapacity,
            let origin = packer.place(size)
        else {
            keepUnfiltered(open)
            return
        }
        let place = SWFPixelBox(low: SIMD2(origin), high: SIMD2(origin &+ size))
        let depth = openLayers.count
        let content: SWFLayerTextures.Content = depth.isMultiple(of: 2) ? .first : .second
        let toPlace = toLayer(from: area, origin: place.low)
        let moved = open.ops.map { op in
            move(op, by: toPlace, outerClips: open.layer.clipCount)
        }
        let toClip = SWFViewportMapping.pixelsToClip(viewportPixels: SIMD2(packer.size))
        let blur = filter.isBlurred ? layerOp(
            kernelUniforms(filter.kernelX, area: place, place: place, toClip: toClip),
            kind: .layer(clipCount: 0, source: content)
        ) : nil
        layers.append(SWFLayerDraw(
            depth: depth, content: content, ops: moved, blur: blur, origin: origin, size: size
        ))
        var mix = kernelUniforms(filter.kernelY, area: area, place: place, toClip: pixelsToClip)
        mix.fill(from: open.layer, filter: filter)
        mix.opacity = openLayers.isEmpty ? opacity : 1
        append(layerOp(mix, kind: .layer(clipCount: open.layer.clipCount, source: content)))
        if !openLayers.isEmpty {
            cover(area)
        }
    }

    /// Without room the object draws with no effect, and the picture's textures grow for the
    /// next frame. Layers inside it are left out, because their pictures belong to its box.
    private mutating func keepUnfiltered(_ open: SWFOpenLayer) {
        skipped += 1
        for op in open.ops {
            if case .layer = op.kind {
                skipped += 1
                continue
            }
            if case var .draw(draw) = uniforms[op.uniformIndex] {
                var own = SWFColorTransform.identity
                own.multiply = draw.colorMultiply
                own.add = draw.colorAdd
                let color = open.layer.color.concatenating(own)
                let fade = SIMD4(1, 1, 1, openLayers.isEmpty ? opacity : 1)
                draw.colorMultiply = color.multiply * fade
                draw.colorAdd = color.add * fade
                uniforms[op.uniformIndex] = .draw(draw)
            }
            append(op)
        }
        if !openLayers.isEmpty {
            cover(open.box)
        }
    }

    /// From the screen's clip space to that of the layer textures.
    private func toLayer(from area: SWFPixelBox, origin: SIMD2<Float>) -> SWFTransform {
        let half = viewport / 2
        let toPixels = SWFTransform(
            scaleX: half.x, scaleY: -half.y, translateX: half.x, translateY: half.y
        )
        let shift = SWFTransform(
            scaleX: 1, scaleY: 1, translateX: origin.x - area.low.x,
            translateY: origin.y - area.low.y
        )
        return SWFViewportMapping.pixelsToClip(viewportPixels: SIMD2(packer.size))
            .concatenating(shift).concatenating(toPixels)
    }

    /// The masks around a layer do not count inside it.
    private mutating func move(
        _ op: SWFDrawOp, by transform: SWFTransform, outerClips: Int
    ) -> SWFDrawOp {
        var moved = op
        switch op.kind {
        case let .content(clips, blend):
            moved.kind = .content(clipCount: max(0, clips - outerClips), blend: blend)
        case let .layer(clips, source):
            moved.kind = .layer(clipCount: max(0, clips - outerClips), source: source)
        case .maskIncrement, .maskDecrement:
            break
        }
        switch uniforms[op.uniformIndex] {
        case var .draw(draw):
            let own = SWFTransform(
                scaleX: draw.transformRotation.x, rotateSkew0: draw.transformRotation.y,
                rotateSkew1: draw.transformRotation.z, scaleY: draw.transformRotation.w,
                translateX: draw.transformTranslation.x, translateY: draw.transformTranslation.y
            )
            let placed = transform.concatenating(own)
            draw.transformRotation = placed.packedLinear
            draw.transformTranslation = placed.packedTranslation
            uniforms[op.uniformIndex] = .draw(draw)
        case var .layer(layer):
            let low = transform.apply(SIMD2(layer.clipRect.x, layer.clipRect.y))
            let high = transform.apply(SIMD2(layer.clipRect.z, layer.clipRect.w))
            layer.clipRect = SIMD4(lowHalf: low, highHalf: high)
            uniforms[op.uniformIndex] = .layer(layer)
        }
        return moved
    }

    private mutating func layerOp(
        _ slot: SWFLayerUniforms, kind: SWFDrawOp.Kind
    ) -> SWFDrawOp {
        uniforms.append(.layer(slot))
        return SWFDrawOp(
            kind: kind, usesGlyphBuffer: true, vertexStart: 0, vertexCount: 6,
            uniformIndex: uniforms.count - 1, bitmapId: nil, glyphCount: 0
        )
    }

    /// The quad over `area` that reads the layer's box at `place`.
    private mutating func kernelUniforms(
        _ kernel: SWFBoxKernel, area: SWFPixelBox, place: SWFPixelBox, toClip: SWFTransform
    ) -> SWFLayerUniforms {
        var slot = SWFLayerUniforms()
        slot.clipRect = SIMD4(
            lowHalf: toClip.apply(area.low), highHalf: toClip.apply(area.high)
        )
        slot.layerRect = SIMD4(lowHalf: place.low, highHalf: place.high)
        slot.kernelStart = UInt32(start(of: kernel))
        slot.kernelCount = UInt32(kernel.half.count)
        slot.kernelStep = kernel.step
        slot.opacity = 1
        return slot
    }

    /// Writes the weights once, four to a vertex.
    private mutating func start(of kernel: SWFBoxKernel) -> Int {
        if let known = kernels[kernel] {
            return known
        }
        let start = glyphVertices.count
        let weights = kernel.half + [Float](
            repeating: 0, count: Self.kernelQuads * 24 - kernel.half.count
        )
        glyphVertices += stride(from: 0, to: weights.count, by: 4).map { index in
            SWFVertex(
                position: SIMD2(weights[index], weights[index + 1]),
                uv: SIMD2(weights[index + 2], weights[index + 3])
            )
        }
        kernels[kernel] = start
        return start
    }
}

nonisolated extension SWFLayerUniforms {
    private static let inner = UInt32(SWFLayerFlag.inner.rawValue)
    private static let knockout = UInt32(SWFLayerFlag.knockout.rawValue)
    private static let hidesObject = UInt32(SWFLayerFlag.hidesObject.rawValue)

    /// The filter's colours and flags, and the blend mode.
    mutating func fill(from layer: SWFSceneLayer, filter: SWFPixelFilter) {
        kind = UInt32(filter.kind.rawValue)
        offset = filter.offset
        blendMode = layer.blend.rawValue
        tintMultiply = layer.color.multiply
        tintAdd = layer.color.add
        switch layer.filter {
        case let .shadow(shadow):
            fill(shadow)
            flags |= shadow.isInner ? Self.inner : 0
            if layer.isText {
                color *= SIMD4(color.w, color.w, color.w, 1)
            }
        case let .bevel(bevel):
            fill(bevel.shadow)
            highlight = bevel.highlight.straight
            flags |= bevel.side == .inner ? Self.inner : 0
        case let .colorMatrix(values) where values.count == SWFFilter.colorMatrixCount:
            let rows = (0 ..< 4).map { row in
                SIMD4(values[(row * 5) ..< (row * 5 + 4)])
            }
            // The colour multipliers go before the matrix, and the rest of the transform after.
            let before = SIMD4(tintMultiply.x, tintMultiply.y, tintMultiply.z, 1)
            matrixRows = simd_float4x4(rows.map { $0 * before })
            tintMultiply = SIMD4(1, 1, 1, tintMultiply.w)
            matrixAdd = SIMD4(values[4], values[9], values[14], values[19]) / 255
        case .colorMatrix, .blur, .other, nil:
            break
        }
    }

    private mutating func fill(_ shadow: SWFShadowFilter) {
        color = shadow.color.straight
        strength = shadow.strength
        flags = (shadow.isKnockout ? Self.knockout : 0)
            | (shadow.drawsSource ? 0 : Self.hidesObject)
    }
}

nonisolated extension SWFColor {
    /// 0 to 1.
    var straight: SIMD4<Float> {
        SIMD4(Float(red), Float(green), Float(blue), Float(alpha)) / 255
    }
}
