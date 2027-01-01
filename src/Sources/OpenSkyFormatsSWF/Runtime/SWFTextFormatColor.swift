// The `color` and `alpha` of a script's `TextFormat`. Both read and write one state, because
// a format keeps the alpha it was read with when a script writes only its colour.
// See docs/skyrim/ui/as2-display-runtime.md#text-colour-and-text-format.

import Foundation

nonisolated final class SWFTextFormatColor {
    /// Hidden from scripts: the format object keeps its state under this name.
    private static let stateName = "__formatColor"

    var rgb: Int?
    var alpha: UInt8?

    static func isSet(_ value: AS2Value) -> Bool {
        switch value {
        case .undefined, .null: false
        default: true
        }
    }

    static func of(_ format: AS2Object) -> SWFTextFormatColor? {
        format.lookup(stateName)?.property.value.objectValue?.hostPayload as? SWFTextFormatColor
    }

    /// Gives `format` its `color`, and its `alpha` when the movie uses the GFx extensions.
    init(of format: AS2Object, in runtime: AS2Runtime) {
        let holder = AS2Object()
        holder.hostPayload = self
        format.define(.object(holder), for: Self.stateName, flags: .dontEnumerate)
        format.addAccessor(
            name: "color",
            getter: runtime.makeNative { [self] _ in
                rgb.map { .number(Double($0)) } ?? .undefined
            },
            setter: runtime.makeNative { [self] context in
                try setRGB(context.argument(0), context)
                return .undefined
            }
        )
        guard runtime.coercion.toBoolean(runtime.globalValue("gfxExtensions")) else { return }
        format.addAccessor(
            name: "alpha",
            getter: runtime.makeNative { [self] _ in
                rgb == nil ? .undefined : .number(Double(alpha ?? 255) * 100 / 255)
            },
            setter: runtime.makeNative { [self] context in
                try setPercent(context.argument(0), context)
                return .undefined
            }
        )
    }

    /// Clearing the colour clears the alpha too.
    func setRGB(_ value: AS2Value, _ context: AS2CallContext) throws {
        let number = Self.isSet(value) ? try context.interpreter.toNumber(value) : .nan
        rgb = number.isFinite ? Int(number) : nil
        if rgb == nil {
            alpha = nil
        }
    }

    private func setPercent(_ value: AS2Value, _ context: AS2CallContext) throws {
        let number = Self.isSet(value) ? try context.interpreter.toNumber(value) : .nan
        alpha = number.isFinite ? UInt8(Int(min(max(number, 0), 100)) * 255 / 100) : nil
    }
}
