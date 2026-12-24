// PlaceObject3 filters and blend mode on scene draws: which of them the game draws, and the
// layers they become. Rules: docs/skyrim/formats/swf-display-list.md#filters-the-game-draws.

import Foundation
import simd

/// How a draw or a layer mixes with the picture behind it. The values are the shader's
/// `SWFBlend`.
nonisolated public enum SWFBlend: UInt32, Equatable, Sendable {
    case normal = 0
    case multiply = 1
    case lighten = 2
    case darken = 3
    case add = 4
    case subtract = 5

    /// The blend of a stored `BlendMode`; nil when the game draws nothing. A mode the game
    /// does not mix in its own way draws as normal.
    init?(mode: UInt8?) {
        switch mode {
        case 3: self = .multiply
        case 5: self = .lighten
        case 6: self = .darken
        case 8: self = .add
        case 9: self = .subtract
        case 11, 12: return nil
        default: self = .normal
        }
    }
}

/// A part of the scene that is drawn on its own first, then filtered and mixed as one picture.
nonisolated public struct SWFSceneLayer: Equatable, Sendable {
    /// nil only mixes the picture.
    public let filter: SWFFilter?
    public let blend: SWFBlend
    /// The masks active around the layer.
    public let clipCount: Int
    /// The object's own colour transform and those of the clips around it. It changes the
    /// finished picture, so it also tints and fades a shadow.
    public var color = SWFColorTransform.identity
    /// The letters of a text field, whose shadow is multiplied by its alpha.
    public var isText = false

    public init(filter: SWFFilter?, blend: SWFBlend, clipCount: Int) {
        self.filter = filter
        self.blend = blend
        self.clipCount = clipCount
    }
}

/// The filters and blend mode one display object gives the draws of its subtree.
nonisolated struct SWFSceneEffects: Equatable, Sendable {
    var filters: [SWFFilter] = []
    var blendMode: UInt8?

    var isEmpty: Bool {
        filters.isEmpty && SWFBlend(mode: blendMode) == .normal
    }

    mutating func update(from placement: SWFPlacement) {
        filters = placement.filters ?? filters
        blendMode = placement.blendMode ?? blendMode
    }

    /// The colour the object's own draws take. The last layer of a filtered object takes it
    /// instead, but the letters of a text field keep it.
    func colorInside(_ color: SWFColorTransform, onText: Bool) -> SWFColorTransform {
        onText || drawnFilters(onText: false).isEmpty ? color : .identity
    }

    /// The filters the game draws on the object, in list order.
    func drawnFilters(onText: Bool) -> [SWFFilter] {
        let kept = filters.prefix(SWFFilter.limit)
        return onText ? Self.textFilters(kept) : kept.compactMap(Self.objectFilter)
    }

    /// An object's filter as the game draws it: the strength does nothing, and a filter whose
    /// first colour is clear is skipped.
    private static func objectFilter(_ filter: SWFFilter) -> SWFFilter? {
        switch filter {
        case var .shadow(shadow):
            shadow.strength = 1
            return shadow.color.alpha == 0 ? nil : .shadow(shadow)
        case let .bevel(bevel):
            return bevel.highlight.alpha == 0 ? nil : filter
        case let .blur(blur):
            return blur.isDrawn ? filter : nil
        case .colorMatrix:
            return filter
        case .other:
            return nil
        }
    }

    /// A text field uses its first shadow or glow. A glow after a shadow adds only its colour
    /// and its blur size.
    private static func textFilters(_ filters: ArraySlice<SWFFilter>) -> [SWFFilter] {
        var first: SWFShadowFilter?
        var hasGlow = false
        return filters.compactMap { filter in
            guard case let .shadow(shadow) = filter else {
                if case let .blur(blur) = filter, blur.isDrawn { return filter }
                return nil
            }
            guard let shown = first else {
                first = shadow
                hasGlow = shadow.isGlow
                return filter
            }
            guard shadow.isGlow, !shown.isGlow, !hasGlow else { return nil }
            hasGlow = true
            var glow = SWFShadowFilter(color: shadow.color)
            glow.blurX = shadow.blurX
            glow.blurY = shadow.blurY
            glow.isGlow = true
            return .shadow(glow)
        }
    }

    /// The commands of one object's subtree, with its effects applied. `outer` is where the
    /// object stands: its whole colour, and the masks around it.
    func apply(
        to commands: [SWFSceneCommand], outer: SWFWalkState, onText: Bool = false
    ) -> [SWFSceneCommand] {
        let clipCount = outer.clipCount
        guard let blend = SWFBlend(mode: blendMode) else { return [] }
        let filters = drawnFilters(onText: onText)
        guard !filters.isEmpty else {
            if blend == .normal {
                return commands
            }
            if commands.count == 1, case .draw(var item, let clips) = commands[0] {
                item.blend = blend
                return [.draw(item: item, clipCount: clips)]
            }
            let layer = SWFSceneLayer(filter: nil, blend: blend, clipCount: clipCount)
            return [.beginLayer(layer)] + commands + [.endLayer]
        }
        return filters.enumerated().reduce(commands) { inner, step in
            let isLast = step.offset == filters.count - 1
            var layer = SWFSceneLayer(
                filter: onText ? step.element.tinted(by: outer.color) : step.element,
                blend: isLast ? blend : .normal, clipCount: clipCount
            )
            layer.color = isLast && !onText ? outer.color : .identity
            layer.isText = onText
            return [.beginLayer(layer)] + inner + [.endLayer]
        }
    }
}

nonisolated extension SWFFilter {
    /// A text field's transform changes the colour of the shadow and the letters on their own.
    /// The shadow is made from the faded letters, so its alpha stays here.
    func tinted(by transform: SWFColorTransform) -> SWFFilter {
        guard case var .shadow(shadow) = self else { return self }
        let color = shadow.color
        let straight = SIMD4(Float(color.red), Float(color.green), Float(color.blue), 255) / 255
        let changed = simd_clamp(
            straight * transform.multiply + transform.add, SIMD4(repeating: 0), SIMD4(repeating: 1)
        ) * 255
        shadow.color = SWFColor(
            red: UInt8(changed.x.rounded()), green: UInt8(changed.y.rounded()),
            blue: UInt8(changed.z.rounded()), alpha: color.alpha
        )
        return .shadow(shadow)
    }
}

nonisolated extension [SWFSceneCommand] {
    /// Applies an object's effects to the commands its subtree added from `start` on.
    mutating func apply(
        _ effects: SWFSceneEffects, from start: Int, outer: SWFWalkState, onText: Bool
    ) {
        guard !effects.isEmpty, start < count else { return }
        let subtree = Array(self[start...])
        replaceSubrange(
            start..., with: effects.apply(to: subtree, outer: outer, onText: onText)
        )
    }
}

nonisolated extension SWFMovieTally {
    mutating func count(shadows filters: [SWFFilter]) {
        for case let .shadow(shadow) in filters {
            let flags = [
                shadow.isInner ? "inner" : nil, shadow.isKnockout ? "knockout" : nil,
                shadow.drawsSource ? nil : "hides object", shadow.isGlow ? "glow" : "drop shadow"
            ]
            for flag in flags.compactMap(\.self) {
                shadowFlags[flag, default: 0] += 1
            }
            shadowLargest = simd_max(
                shadowLargest, SIMD2(max(shadow.blurX, shadow.blurY), shadow.distance)
            )
        }
    }
}
