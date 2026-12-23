// The area of a character that is not on the display list, which a button's HitTest
// records name. See docs/skyrim/formats/swf-display-list.md#buttons.

import Foundation
import simd

nonisolated extension SWFMovie {
    /// True when the character `id` covers a point in its own twips: a shape on its
    /// triangles, text on its box, a sprite through its first frame, and a button through
    /// its HitTest records.
    func hits(
        _ id: UInt16,
        at point: SIMD2<Float>,
        meshes: SWFShapeCache,
        remainingDepth: Int = SWFDisplayObject.maximumTreeDepth
    ) -> Bool {
        guard remainingDepth > 0 else { return false }
        func child(_ id: UInt16, _ matrix: SWFMatrix) -> Bool {
            guard let inverse = SWFTransform(matrix: matrix).inverted else { return false }
            return hits(
                id, at: inverse.apply(point), meshes: meshes, remainingDepth: remainingDepth - 1
            )
        }
        switch characters[id] {
        case let .shape(shape):
            return SWFBoundsBox(rect: shape.bounds).contains(point)
                && meshes.mesh(for: shape).contains(point)
        case let .staticText(text):
            return SWFBoundsBox(rect: text.bounds).contains(point)
        case let .editText(text):
            return SWFBoundsBox(rect: text.bounds).contains(point)
        case let .sprite(sprite):
            return sprite.timeline.frame1.contains {
                $0.clipDepth == nil && child($0.characterId, $0.matrix)
            }
        case let .button(button):
            return button.records.contains {
                $0.states.contains(.hitTest) && child($0.characterId, $0.matrix)
            }
        default:
            return false
        }
    }
}
