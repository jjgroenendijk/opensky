// The CPU half of the SWF layer: walks the flattened command stream and makes the draws,
// their uniforms, and the glyph vertices. RendererSWFPass.swift encodes the result.

import OpenSkyFormatsSWF
import OpenSkyRenderCore
import OpenSkyShaderTypes
import simd

/// One encoded draw of the SWF layer.
nonisolated struct SWFDrawOp: Sendable {
    enum Kind: Sendable {
        case content(clipCount: Int, blend: SWFBlend)
        /// Mixes a finished layer into the picture; its pictures lie in `source`.
        case layer(clipCount: Int, source: SWFLayerTextures.Content)
        case maskIncrement
        case maskDecrement
    }

    var kind: Kind
    let usesGlyphBuffer: Bool
    let vertexStart: Int
    let vertexCount: Int
    let uniformIndex: Int
    let bitmapId: UInt16?
    let glyphCount: Int

    var isMask: Bool {
        switch kind {
        case .maskIncrement, .maskDecrement: true
        case .content, .layer: false
        }
    }
}

/// One uniform slot of the ring.
nonisolated enum SWFOpUniforms {
    case draw(SWFDrawUniforms)
    case layer(SWFLayerUniforms)
}

/// Per-frame CPU pass: walks the flattened command stream, producing draw ops
/// with their uniforms and the glyph-quad vertices for text draws.
nonisolated struct SWFFrameBuilder {
    let movie: SWFMovieResources
    let glyphAtlas: UIGlyphAtlas
    /// Character-local twips -> framebuffer pixels for the stage.
    let stageToPixels: SWFTransform
    /// Framebuffer pixels -> NDC.
    let pixelsToClip: SWFTransform
    let viewport: SIMD2<Float>

    /// The draws into the picture itself.
    var ops: [SWFDrawOp] = []
    var uniforms: [SWFOpUniforms] = []
    /// Glyph quads, and the weights of the blurs.
    var glyphVertices: [SWFVertex] = []
    var skipped = 0
    /// The layers the walk is in, the innermost last.
    var openLayers: [SWFOpenLayer] = []
    /// The finished layers, which draw before `ops`.
    var layers: [SWFLayerDraw] = []
    /// Shared by the frames that are on screen together.
    var packer: SWFLayerPacker
    /// The place of each blur's weights in `glyphVertices`.
    var kernels: [SWFBoxKernel: Int] = [:]
    /// Multiplies every draw's alpha: the HUD Opacity setting.
    var opacity: Float = 1

    init(
        movie: SWFMovieResources,
        viewport: SIMD2<Float>,
        contentScale: Float,
        glyphAtlas: UIGlyphAtlas,
        packer: SWFLayerPacker = SWFLayerPacker(size: .zero)
    ) {
        self.movie = movie
        self.viewport = viewport
        self.packer = packer
        self.glyphAtlas = glyphAtlas
        stageToPixels = SWFViewportMapping.twipsToPixels(
            frameSize: movie.scene.movie.frameSize,
            viewportPixels: viewport,
            contentScale: contentScale
        )
        pixelsToClip = SWFViewportMapping.pixelsToClip(viewportPixels: viewport)
    }

    mutating func build() {
        for (index, command) in movie.commands.enumerated() {
            switch command {
            case let .beginClip(masks):
                appendMasks(masks, kind: .maskIncrement)
            case let .endClip(masks):
                appendMasks(masks, kind: .maskDecrement)
            case let .draw(item, clipCount):
                appendDraw(item: item, clipCount: clipCount, commandIndex: index)
            case let .beginLayer(layer):
                openLayers.append(SWFOpenLayer(layer: layer))
            case .endLayer:
                closeLayer()
            }
        }
    }

    private mutating func appendMasks(_ masks: [SWFSceneItem], kind: SWFDrawOp.Kind) {
        for mask in masks {
            guard
                case let .shape(id) = mask.content,
                let entry = movie.shapes[id], entry.vertexCount > 0,
                uniforms.count < movie.drawCapacity
            else {
                skipped += 1
                continue
            }
            uniforms.append(.draw(makeUniforms(
                transform: clipTransform(for: mask),
                fill: .solid(SIMD4(repeating: 0)),
                colorTransform: .identity
            )))
            append(SWFDrawOp(
                kind: kind,
                usesGlyphBuffer: false,
                vertexStart: entry.vertexStart,
                vertexCount: entry.vertexCount,
                uniformIndex: uniforms.count - 1,
                bitmapId: nil,
                glyphCount: 0
            ))
        }
    }

    private mutating func appendDraw(item: SWFSceneItem, clipCount: Int, commandIndex: Int) {
        switch item.content {
        case let .shape(id):
            appendShapeDraw(item: item, shapeId: id, clipCount: clipCount)
        case .staticText, .editText:
            appendTextDraw(item: item, clipCount: clipCount, commandIndex: commandIndex)
        }
    }

    private mutating func appendShapeDraw(item: SWFSceneItem, shapeId: UInt16, clipCount: Int) {
        guard let entry = movie.shapes[shapeId] else {
            skipped += 1
            return
        }
        let transform = clipTransform(for: item)
        grow(by: entry.bounds, through: stageToPixels.concatenating(item.transform))
        for run in entry.runs {
            guard uniforms.count < movie.drawCapacity else {
                skipped += 1
                continue
            }
            var drawUniforms = makeUniforms(
                transform: transform,
                fill: run.fill,
                colorTransform: item.colorTransform
            )
            if let grid = item.scalingGrid {
                drawUniforms.scaleGrid = grid.grid
                drawUniforms.scaleGridBounds = grid.bounds
                drawUniforms.scaleGridScale = grid.scale
            }
            uniforms.append(.draw(drawUniforms))
            let bitmapId: UInt16? = if case let .bitmap(id, _, _) = run.fill {
                id
            } else {
                nil
            }
            append(SWFDrawOp(
                kind: .content(clipCount: clipCount, blend: item.blend),
                usesGlyphBuffer: false,
                vertexStart: run.vertexStart,
                vertexCount: run.vertexCount,
                uniformIndex: uniforms.count - 1,
                bitmapId: bitmapId,
                glyphCount: 0
            ))
        }
    }

    /// Character-local twips -> NDC for one item.
    func clipTransform(for item: SWFSceneItem) -> SWFTransform {
        pixelsToClip.concatenating(stageToPixels).concatenating(item.transform)
    }

    func makeUniforms(
        transform: SWFTransform,
        fill: SWFMovieResources.ResolvedFill,
        colorTransform: SWFColorTransform,
        fillMode: SWFFillMode? = nil
    ) -> SWFDrawUniforms {
        var uniforms = SWFDrawUniforms()
        // A layer takes the opacity when it is mixed.
        let opacity = openLayers.isEmpty ? opacity : 1
        uniforms.transformRotation = transform.packedLinear
        uniforms.transformTranslation = transform.packedTranslation
        uniforms.colorMultiply = colorTransform.multiply * SIMD4(1, 1, 1, opacity)
        uniforms.colorAdd = colorTransform.add * SIMD4(1, 1, 1, opacity)
        switch fill {
        case let .solid(color):
            uniforms.baseColor = color
            uniforms.fillMode = UInt32((fillMode ?? .solid).rawValue)
        case let .bitmap(id, toUV, tiled):
            uniforms.fillMode = UInt32(SWFFillMode.bitmap.rawValue)
            uniforms.fillRotation = toUV.packedLinear
            uniforms.fillTranslation = toUV.packedTranslation
            uniforms.bitmapTiled = tiled ? 1 : 0
            uniforms.sourcePremultiplied = movie.bitmaps[id]?.premultiplied == true ? 1 : 0
        case let .gradient(row, toSquare, radial, focal, spread):
            let mode: SWFFillMode = focal != nil
                ? .focalRadialGradient : radial ? .radialGradient : .linearGradient
            uniforms.fillMode = UInt32(mode.rawValue)
            uniforms.gradientFocal = focal ?? 0
            uniforms.fillRotation = toSquare.packedLinear
            uniforms.fillTranslation = toSquare.packedTranslation
            uniforms.gradientSpread = UInt32(spread.rawValue)
            uniforms.gradientV = (Float(row) + 0.5) / Float(max(1, movie.gradientRowCount))
        }
        return uniforms
    }
}
