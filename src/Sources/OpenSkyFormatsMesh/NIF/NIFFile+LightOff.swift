// The parts of a model that a placed light that is off (docs/skyrim/formats/lighting.md) and
// an arrow (docs/skyrim/items/dropped-items.md) do not show.

import Foundation
import OpenSkyFormatsCore

nonisolated extension NIFFile {
    /// The node that holds the flame of a torch.
    static let flameNodeName = "TorchFire"

    /// Whether a node with this name is the flame of a light that is off.
    func hidesFlame(_ name: String?) -> Bool {
        lightIsOff && name?.caseInsensitiveCompare(Self.flameNodeName) == .orderedSame
    }

    /// Whether the walk leaves `block` with this name out, with everything below it.
    func hides(_ block: NIFBlock, named name: String?) -> Bool {
        hidesFlame(name) || ammunition?.hides(
            name, isAddOnNode: block.typeName == NIFValueNode.typeName
        ) == true
    }

    /// Whether a lit shape `depth` steps below the root loses its emissive colour. A shape
    /// that hangs on the root itself keeps it.
    func darkensShape(depth: Int) -> Bool {
        lightIsOff && depth > 1
    }
}
